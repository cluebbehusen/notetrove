import Foundation
import NotebookFormat

/// The changes that turn the files of a notebook into a merged notebook, in an order in which stopping at any point
/// loses nothing: assets, new pages, changed pages, the page list, and only then removals.
struct ChangePlan {
    /// A file with a version of a page that is about to be changed or removed.
    struct ReplacedPage {
        let id: PageID
        let entry: FileEntry
        let isCurrent: Bool
        let isDeleted: Bool
    }

    private(set) var changes: [FileChange] = []
    private(set) var replacedPages: [ReplacedPage] = []
    /// Documents that can't be written, or have to wait for those. Everything else is written.
    private(set) var problems: [FileProblem] = []
    private let versions: NotebookVersions
    private let isCompressed: Bool
    private var blockedNames: Set<String>

    /// `notebook` lists all pages, and contains those that may differ from their file. `loaded` are the pages that were
    /// read from the files of `versions`. When ink moves from one page to another, its destination has to come first. Pages
    /// that have lost something are therefore written last, and in this `order` if there are several.
    init(
        from versions: NotebookVersions,
        loaded: [FileEntry: Page],
        to notebook: Notebook,
        order: [PageID] = [],
        assets: [(AssetName, URL)] = []
    ) {
        self.versions = versions
        isCompressed = notebook.pageList.storesPagesCompressed
        blockedNames = Set(versions.problems.map(\.name))
        changes = assets.map { .addAsset(name: "assets/\($0.text)", from: $1) }
        writePages(of: notebook, loaded: loaded, order: order)
        writePageList(notebook.pageList)
        removeOtherVersions(of: notebook)
    }

    // MARK: Pages

    private mutating func writePages(of notebook: Notebook, loaded: [FileEntry: Page], order: [PageID]) {
        let ordered = order.compactMap { notebook.pages[$0] }
        let others = notebook.pages.values.filter { !order.contains($0.id) }.sorted { $0.id < $1.id }
        let changed = (ordered + others).filter { page in
            currentFile(of: page.id).map { loaded[$0] != page } ?? true
        }
        let contents = changed.reduce(into: [:]) { $0[$1.id] = self.contents(of: $1) }
        let isComplete = contents.count == changed.count

        var replacements: [FileChange] = []
        // What is missing on a page may have moved to another one, and that one has to be written first.
        var reductions: [Reduction] = []
        for page in changed {
            guard let contents = contents[page.id] else { continue }
            let old = currentFile(of: page.id)
            let before = old.flatMap { loaded[$0] }.flatMap { page.keepsContents(of: $0) ? nil : $0 }
            if !isComplete, before != nil {
                block(page.id, .waitsForOtherPage)
                continue
            }
            let change = FileChange.write(name: name(of: page.id), contents: contents, replacing: old)
            if let old {
                if let before {
                    reductions.append(Reduction(change, from: before, to: page))
                } else {
                    replacements.append(change)
                }
                replacedPages.append(ReplacedPage(id: page.id, entry: old, isCurrent: true, isDeleted: false))
            } else {
                changes.append(change)
            }
        }
        changes += replacements + Reduction.inWritingOrder(reductions)
    }

    private mutating func contents(of page: Page) -> [UInt8]? {
        guard !isBlocked(page.id) else { return nil }
        do {
            return try DocumentFile.write(page, compressed: isCompressed)
        } catch {
            block(page.id, .notWritable(error))
            return nil
        }
    }

    private mutating func block(_ page: PageID, _ reason: FileProblem.Reason) {
        blockedNames.insert(name(of: page))
        problems.append(FileProblem(name: name(of: page), page: page, reason: reason))
    }

    private func name(of page: PageID) -> String {
        FileName.path(of: page, isCompressed: isCompressed)
    }

    /// The file that a new version of the page replaces.
    private func currentFile(of page: PageID) -> FileEntry? {
        versions.pages[page]?.first { $0.entry.name == name(of: page) && !$0.entry.isConflictVersion }?.entry
    }

    // MARK: The page list

    private mutating func writePageList(_ pageList: PageList) {
        let old = versions.pageLists.first { $0.isInPlace }
        guard old?.pageList != pageList, !isPageListBlocked else { return }
        do {
            let contents = try DocumentFile.write(pageList)
            changes.append(.write(name: "notebook.json", contents: contents, replacing: old?.entry))
        } catch {
            blockedNames.insert("notebook.json")
            problems.append(FileProblem(name: "notebook.json", page: nil, reason: .notWritable(error)))
        }
    }

    // MARK: Removals

    private mutating func removeOtherVersions(of notebook: Notebook) {
        let listed = Set(notebook.pageList.pages)
        for (id, pageVersions) in versions.pages.sorted(by: { $0.key < $1.key }) where !isBlocked(id) {
            let isDeleted = !listed.contains(id) && !isPageListBlocked
            // Pages that aren't part of `notebook` weren't written, so one of their files has to stay.
            let kept = notebook.pages[id] == nil ? pageVersions.first?.entry : currentFile(of: id)
            for entry in pageVersions.map(\.entry) where isDeleted || entry != kept {
                changes.append(.remove(entry))
                let isCurrent = entry == pageVersions.first?.entry
                replacedPages.append(ReplacedPage(id: id, entry: entry, isCurrent: isCurrent, isDeleted: isDeleted))
            }
        }
        if !isPageListBlocked {
            changes += versions.pageLists.filter { !$0.isInPlace }.map { .remove($0.entry) }
        }
        changes += versions.garbage.map(FileChange.remove)
    }

    /// Whether the file of a page exists and can't be used, or its new version can't be written. Then other versions of
    /// the page stay as well.
    private func isBlocked(_ page: PageID) -> Bool {
        blockedNames.contains(FileName.path(of: page, isCompressed: true))
            || blockedNames.contains(FileName.path(of: page, isCompressed: false))
    }

    private var isPageListBlocked: Bool {
        blockedNames.contains("notebook.json")
    }
}

/// The new version of a page that has lost something.
private struct Reduction {
    private let change: FileChange
    private let lost: Set<PagePart>
    private let gained: Set<PagePart>

    init(_ change: FileChange, from before: Page, to after: Page) {
        self.change = change
        let (old, new) = (before.parts, after.parts)
        lost = old.subtracting(new)
        gained = new.subtracting(old)
    }

    /// A page comes after those that have got something from it. If pages have exchanged parts, one has to be first.
    static func inWritingOrder(_ reductions: [Reduction]) -> [FileChange] {
        // A part can have got another id on its way. Then its new page can only be told by having gained something.
        var waiting = reductions.filter { !$0.gained.isEmpty } + reductions.filter(\.gained.isEmpty)
        var changes: [FileChange] = []
        while !waiting.isEmpty {
            let next = waiting.firstIndex { page in waiting.allSatisfy { $0.gained.isDisjoint(with: page.lost) } }
            changes.append(waiting.remove(at: next ?? 0).change)
        }
        return changes
    }
}

/// Something that can move from one page to another.
private enum PagePart: Hashable {
    case stroke(StrokeID)
    case item(ItemID)
}

extension Page {
    fileprivate var parts: Set<PagePart> {
        Set(strokeIDs.map(PagePart.stroke) + itemIDs.map(PagePart.item))
    }

    /// Whether everything on another version of the page is still here. What is missing may have moved to another page.
    fileprivate func keepsContents(of before: Page) -> Bool {
        items.count >= before.items.count && erasedStrokes.isSubset(of: before.erasedStrokes)
            && parts.isSuperset(of: before.parts)
    }
}
