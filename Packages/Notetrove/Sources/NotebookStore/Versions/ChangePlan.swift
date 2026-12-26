import Foundation
import NotebookFormat

/// The changes that turn the files of a notebook into a merged notebook, in an order in which stopping at any point
/// loses nothing: assets, new pages, changed pages, the page list, and only then removals.
struct ChangePlan {
    private(set) var changes: [FileChange] = []
    /// Files with the current version of pages that are about to be changed or removed.
    private(set) var replacedPages: [(PageID, FileEntry)] = []
    /// Documents that can't be written. Everything else is.
    private(set) var problems: [FileProblem] = []
    private let versions: NotebookVersions
    private var blockedNames: Set<String>

    /// `notebook` lists all pages, and contains those that may differ from their file. `loaded` are the pages that were
    /// read from the files of `versions`.
    init(
        from versions: NotebookVersions,
        loaded: [FileEntry: Page],
        to notebook: Notebook,
        assets: [(AssetName, URL)] = []
    ) {
        self.versions = versions
        blockedNames = Set(versions.problems.map(\.name))
        changes = assets.map { .addAsset(name: "assets/\($0.text)", from: $1) }
        writePages(of: notebook, loaded: loaded)
        writePageList(notebook.pageList)
        removeOtherVersions(listed: Set(notebook.pageList.pages))
    }

    private mutating func writePages(of notebook: Notebook, loaded: [FileEntry: Page]) {
        var changed: [FileChange] = []
        for (id, page) in notebook.pages.sorted(by: { $0.key < $1.key }) where !isBlocked(id) {
            let old = versions.pages[id]?.first { $0.isInPlace }?.entry
            if let old, loaded[old] == page { continue }
            let isCompressed = notebook.pageList.storesPagesCompressed
            let name = FileName.path(of: id, isCompressed: isCompressed)
            let written = contents(of: name, page: id) { () throws(DocumentError) in
                try DocumentFile.write(page, compressed: isCompressed)
            }
            guard let written else { continue }
            let change = FileChange.write(
                name: name,
                contents: written,
                replacing: old
            )
            if let old {
                changed.append(change)
                replacedPages.append((id, old))
            } else {
                changes.append(change)
            }
        }
        changes += changed
    }

    private mutating func writePageList(_ pageList: PageList) {
        let old = versions.pageLists.first { $0.isInPlace }
        guard old?.pageList != pageList, !isPageListBlocked else { return }
        let written = contents(of: "notebook.json", page: nil) { () throws(DocumentError) in
            try DocumentFile.write(pageList)
        }
        guard let written else { return }
        changes.append(.write(name: "notebook.json", contents: written, replacing: old?.entry))
    }

    private mutating func contents(
        of name: String,
        page: PageID?,
        _ write: () throws(DocumentError) -> [UInt8]
    ) -> [UInt8]? {
        do {
            return try write()
        } catch {
            problems.append(FileProblem(name: name, page: page, reason: .notWritable(error)))
            blockedNames.insert(name)
            return nil
        }
    }

    private mutating func removeOtherVersions(listed: Set<PageID>) {
        for (id, pageVersions) in versions.pages.sorted(by: { $0.key < $1.key }) where !isBlocked(id) {
            let isDeleted = !listed.contains(id) && !isPageListBlocked
            let removed = pageVersions.filter { isDeleted || !$0.isInPlace }.map(\.entry)
            changes += removed.map(FileChange.remove)
            replacedPages += removed.map { (id, $0) }
        }
        if !isPageListBlocked {
            changes += versions.pageLists.filter { !$0.isInPlace }.map { .remove($0.entry) }
        }
        changes += versions.garbage.map(FileChange.remove)
    }

    /// Whether the file of a page exists and can't be used. Then other versions of the page stay as well, because they
    /// can't be put in its place.
    private func isBlocked(_ page: PageID) -> Bool {
        blockedNames.contains(FileName.path(of: page, isCompressed: true))
            || blockedNames.contains(FileName.path(of: page, isCompressed: false))
    }

    private var isPageListBlocked: Bool {
        blockedNames.contains("notebook.json")
    }
}
