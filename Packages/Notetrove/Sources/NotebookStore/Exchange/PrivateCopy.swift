public import Foundation
public import NotebookFormat

/// The copy of a notebook that the app works with. Nobody else changes it.
///
/// The shared notebook can be replaced at any time, and a sync service can bring back an old version of it without a
/// word. Edits are therefore saved here first, and then exchanged with the shared notebook.
public actor PrivateCopy {
    private static let attempts = 6

    private let files: PackageFolder
    private let history: PageHistory
    private let unsentMark: URL
    private var reader = NotebookReader()
    private var sharedReader = NotebookReader()
    /// Pages whose version from before this session is in the history.
    private var pagesInHistory: Set<PageID> = []
    /// Counts saves, so that an exchange knows whether it has sent the latest.
    private var saves = 0

    public private(set) var pageList: PageList

    /// `folder` contains the notebook itself, the history of its pages, and a mark while something isn't sent.
    public init(at folder: URL) throws(StoreError) {
        try self.init(at: folder, files: PackageFolder(folder.appending(path: "notebook")))
    }

    init(at folder: URL, files: PackageFolder) throws(StoreError) {
        self.files = files
        history = PageHistory(url: folder.appending(path: "history"))
        unsentMark = folder.appending(path: "unsent")
        do {
            let versions = try reader.readFolder(files, pages: [])
            guard let list = versions.pageLists.first?.pageList else {
                throw Self.error(for: versions.problems.first?.reason)
            }
            pageList = list
        } catch let error as FileError {
            throw .file(error)
        } catch {
            throw error as? StoreError ?? .file(.failed(name: "notebook.json", code: EIO))
        }
    }

    private static func error(for reason: FileProblem.Reason?) -> StoreError {
        switch reason {
        case .unreadable(let error): .unreadablePageList(error)
        case .failed(let error): .file(error)
        default: .file(.notFound("notebook.json"))
        }
    }

    public var hasUnsentChanges: Bool {
        FileManager.default.fileExists(atPath: unsentMark.path)
    }
}

// MARK: - Pages

/// What is known about a page. Only a page that is `ready` can be edited.
public enum PageState: Hashable, Sendable {
    case ready(Page)
    /// There is no file. The page may be on another device, or on its way.
    case missing
    case unusable(FileProblem.Reason)
}

extension PrivateCopy {
    public func page(_ id: PageID) throws(FileError) -> PageState {
        let versions = try reader.readFolder(files, pages: [id])
        if let version = versions.pages[id]?.first {
            return .ready(try load(version))
        }
        return versions.problems.first { $0.page == id }.map { .unusable($0.reason) } ?? .missing
    }

    public func earlierVersions(of page: PageID) throws -> [EarlierPage] {
        try history.versions(of: page)
    }

    private func load(_ version: PageVersion) throws(FileError) -> Page {
        do {
            return try DocumentFile.readPage(try files.read(version.entry))
        } catch let error as FileError {
            throw error
        } catch {
            throw .changed(version.entry.name)
        }
    }

    private func load(_ versions: [PageVersion]) throws(FileError) -> [FileEntry: Page] {
        var pages: [FileEntry: Page] = [:]
        for version in versions {
            pages[version.entry] = try load(version)
        }
        return pages
    }
}

// MARK: - Saving

/// What is in the private copy after a save or an exchange.
public struct SavedState: Sendable {
    public let pageList: PageList
    /// Pages that differ from what the app had passed, or had loaded before.
    public let replacedPages: [PageID: Page]
    public let notes: [MergeNote]
    /// Files that can't be read, and documents that couldn't be written. Nothing has replaced these files.
    public let problems: [FileProblem]
}

extension PrivateCopy {
    /// Saves changed pages, and the page list if it has changed.
    ///
    /// An exchange can have replaced a page while someone was writing on it. The two versions are then merged.
    public func save(_ pages: [Page], pageList newList: PageList? = nil) throws(StoreError) -> SavedState {
        let newList = newList ?? pageList
        let removed = Set(pageList.pages).subtracting(newList.pages)
        do {
            let versions = try reader.readFolder(files, pages: removed.union(pages.map(\.id)))
            let loaded = try load(versions.pages.values.flatMap(\.self))
            let current = Notebook(
                pageList: pageList,
                pages: Dictionary(uniqueKeysWithValues: loaded.values.map { ($0.id, $0) })
            )
            let edited = Notebook(
                pageList: newList,
                pages: Dictionary(pages.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            )
            let others = Set(pageList.pages).subtracting(current.pages.keys).subtracting(edited.pages.keys)
            let (merged, notes) = try current.merged(with: edited, notLoaded: others)
            try markUnsent()
            let problems = try write(
                merged,
                over: versions,
                loaded: loaded,
                keepsHistory: { !self.pagesInHistory.contains($0) }
            )
            saves += 1
            let replaced = merged.pages.filter { edited.pages[$0.key] != $0.value }
            return SavedState(
                pageList: pageList,
                replacedPages: replaced,
                notes: notes,
                problems: versions.problems + problems
            )
        } catch {
            throw StoreError(error)
        }
    }

    private func write(
        _ notebook: Notebook,
        over versions: NotebookVersions,
        loaded: [FileEntry: Page],
        assets: [(AssetName, URL)] = [],
        keepsHistory: (PageID) -> Bool
    ) throws(FileError) -> [FileProblem] {
        let plan = ChangePlan(from: versions, loaded: loaded, to: notebook, assets: assets)
        for (id, entry) in plan.replacedPages where keepsHistory(id) {
            try history.keep(id, in: entry, of: files)
            pagesInHistory.insert(id)
        }
        try files.apply(plan.changes)
        pageList = notebook.pageList
        return plan.problems
    }

    private func markUnsent() throws(FileError) {
        guard !hasUnsentChanges else { return }
        guard FileManager.default.createFile(atPath: unsentMark.path, contents: nil) else {
            throw .failed(name: "unsent", code: EIO)
        }
    }
}

// MARK: - Exchange

extension PrivateCopy {
    /// Merges the shared notebook with this one, saves the result here, and then writes what the shared one lacks.
    public func exchange(with shared: any NotebookFiles) async throws(StoreError) -> SavedState {
        for attempt in 0..<Self.attempts {
            do {
                return try await exchangeOnce(with: shared)
            } catch let error as FileError where error.isChanged {
                // Two devices that failed together shouldn't try again together.
                let pause = Double.random(in: 0.02...0.1) * Double(1 << attempt)
                do {
                    try await Task.sleep(for: .seconds(pause))
                } catch {
                    break
                }
            } catch {
                throw StoreError(error)
            }
        }
        throw .keepsChanging
    }

    private func exchangeOnce(with shared: any NotebookFiles) async throws -> SavedState {
        let theirs = try await readShared(shared)
        try await readAhead()

        // Someone can save here at every `await`. After the last one, everything is up to date.
        var theirPages: [FileEntry: Page] = [:]
        var assets: [AssetName: URL] = [:]
        let downloads = TemporaryFolder()
        var mine = try reader.readFolder(files)
        while true {
            let unchanged = SideMerge(mine: mine, theirs: theirs).unchanged
            let pages = SideMerge.changed(in: theirs, unchanged: unchanged).filter { theirPages[$0.entry] == nil }
            let newAssets = theirs.assets.filter { mine.assets[$0.key] == nil && assets[$0.key] == nil }
            if pages.isEmpty, newAssets.isEmpty { break }
            for version in pages {
                theirPages[version.entry] = try await NotebookReader.page(version, from: shared)
            }
            for (name, entry) in newAssets {
                assets[name] = try await downloads.copy(name, entry, from: shared)
            }
            mine = try reader.readFolder(files)
        }

        let savesBefore = saves
        let merge = SideMerge(mine: mine, theirs: theirs)
        let myPages = try load(SideMerge.changed(in: mine, unchanged: merge.unchanged))
        let (merged, notes) = try merge.merged(myPages: myPages, theirPages: theirPages, pageList: pageList)
        let intact = assets.compactMap { name, url in url == TemporaryFolder.damaged ? nil : (name, url) }
        var problems = mine.problems + theirs.problems
        problems += try write(merged, over: mine, loaded: myPages, assets: intact) { _ in true }

        let missingAssets = mine.assets.filter { theirs.assets[$0.key] == nil }
            .map { ($0.key, files.url.appending(path: $0.value.name)) }
        let plan = ChangePlan(from: theirs, loaded: theirPages, to: merged, assets: missingAssets)
        problems += plan.problems
        if !plan.changes.isEmpty {
            try await shared.apply(plan.changes)
        }
        if saves == savesBefore, !problems.contains(where: \.keepsSomethingUnsent), hasUnsentChanges {
            try FileManager.default.removeItem(at: unsentMark)
        }
        let before = Dictionary(myPages.values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return SavedState(
            pageList: merged.pageList,
            replacedPages: merged.pages.filter { before[$0.key] != $0.value },
            notes: notes,
            problems: problems
        )
    }

    private func readShared(_ shared: any NotebookFiles) async throws -> NotebookVersions {
        var reader = sharedReader
        let versions: NotebookVersions
        do {
            versions = try await reader.read(shared)
        } catch  where error.isNotFound {
            throw StoreError.sharedNotebookIsGone
        }
        sharedReader = reader
        if let id = versions.pageLists.first?.pageList.id, id != pageList.id {
            throw StoreError.differentNotebook
        }
        return versions
    }

    /// Reads the own files in the background, so that a large notebook doesn't keep others waiting.
    private func readAhead() async throws {
        var ahead = reader
        _ = try await ahead.read(files)
        reader = ahead
    }
}

extension StoreError {
    fileprivate init(_ error: any Error) {
        self =
            switch error {
            case let error as StoreError: error
            case let error as FileError: .file(error)
            case is DifferentNotebooksError: .differentNotebook
            default: .file(.failed(name: "", code: EIO))
            }
    }
}

extension FileError {
    var isChanged: Bool {
        if case .changed = self { true } else { false }
    }
}
