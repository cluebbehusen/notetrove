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
    private var reader = NotebookReader(leftoverAge: 0)
    private var sharedReader = NotebookReader()
    /// Pages whose version from before this session is in the history.
    private var pagesInHistory: Set<PageID> = []
    /// Assets of the shared notebook that aren't worth copying again.
    private var damagedAssets: Set<FileEntry> = []
    /// Counts attempts to save, so that an exchange knows whether it has sent the latest.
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
        let versions: NotebookVersions
        do {
            versions = try reader.readFolder(files, pages: [])
        } catch {
            throw .file(error)
        }
        guard let list = versions.pageLists.first?.pageList else {
            throw Self.error(for: versions.problems.first?.reason)
        }
        pageList = list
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
    public func page(_ id: PageID) -> PageState {
        let form = pageList.storesPagesCompressed
        let names = [form, !form].map { FileName.path(of: id, isCompressed: $0) }
        do {
            guard let entry = try files.entries(named: names).first else { return .missing }
            let page = try DocumentFile.readPage(try files.read(entry))
            return page.id == id ? .ready(page) : .unusable(.wrongName)
        } catch let error as DocumentError {
            return .unusable(.unreadable(error))
        } catch {
            return .unusable(.failed(FileError(error, name: names[0])))
        }
    }

    public func earlierVersions(of page: PageID) throws -> [EarlierPage] {
        try history.versions(of: page)
    }

    private func load(_ versions: [PageVersion]) throws(FileError) -> [FileEntry: Page] {
        var pages: [FileEntry: Page] = [:]
        for version in versions {
            do {
                pages[version.entry] = try DocumentFile.readPage(try files.read(version.entry))
            } catch {
                throw FileError(error, name: version.entry.name)
            }
        }
        return pages
    }
}

// MARK: - Saving

/// What a save or an exchange has changed apart from what the app had asked for.
public struct ChangeReport: Sendable {
    /// Pages to load again. Their contents aren't given here, because someone may have saved another version since.
    public internal(set) var changedPages: Set<PageID> = []
    public internal(set) var notes: [MergeNote] = []
    /// Files that can't be read, and documents that couldn't be written. Nothing has replaced these files.
    public internal(set) var problems: [FileProblem] = []
}

extension PrivateCopy {
    /// Saves changed pages, and the page list if it has changed.
    ///
    /// Pages are written in the given order. If something moves from one page to another, the page it moves to has to
    /// come first. An exchange can have replaced a page while someone was writing on it. The two versions are then
    /// merged.
    public func save(_ pages: [Page], pageList newList: PageList? = nil) throws(StoreError) -> ChangeReport {
        saves += 1
        do {
            try markUnsent()
            let removed = newList.map { Set(pageList.pages).subtracting($0.pages) } ?? []
            let versions = try reader.readFolder(files, pages: removed.union(pages.map(\.id)))
            // A save that failed halfway can have written the page list.
            let savedList = versions.pageLists.first?.pageList ?? pageList
            let loaded = try load(versions.pages.values.flatMap(\.self))
            let (current, ownNotes) = try SideMerge.notebook(from: versions, loaded, pageList: savedList)
            let edited = Notebook(
                pageList: newList ?? savedList,
                pages: Dictionary(pages.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            )
            let others = Set(savedList.pages).subtracting(current.pages.keys).subtracting(edited.pages.keys)
            let (merged, notes) = try current.merged(with: edited, notLoaded: others)
            let problems = try write(merged, over: versions, loaded: loaded, order: pages.map(\.id))
            return ChangeReport(
                changedPages: Set(merged.pages.filter { edited.pages[$0.key] != $0.value }.keys),
                notes: ownNotes.filter { !notes.contains($0) } + notes,
                problems: versions.problems + problems
            )
        } catch {
            throw StoreError(error)
        }
    }

    /// Takes in what a save that was cut off has left behind. Later edits could count as newer than it otherwise.
    func recover() throws {
        guard try files.list().contains(where: { FileName($0.name).isLeftover }) else { return }
        var report = ChangeReport()
        _ = try merge(try reader.readFolder(files), with: NotebookVersions(), [:], [:], report: &report)
    }

    private func write(
        _ notebook: Notebook,
        over versions: NotebookVersions,
        loaded: [FileEntry: Page],
        order: [PageID] = [],
        assets: [(AssetName, URL)] = [],
        keepsEveryVersion: Bool = false
    ) throws(FileError) -> [FileProblem] {
        let plan = ChangePlan(from: versions, loaded: loaded, to: notebook, order: order, assets: assets)
        var problems = plan.problems
        for page in plan.replacedPages
        where keepsEveryVersion || page.isDeleted || !page.isCurrent || !pagesInHistory.contains(page.id) {
            do {
                try history.keep(page.id, in: page.entry, of: files)
                if page.isCurrent { pagesInHistory.insert(page.id) }
            } catch {
                problems.append(FileProblem(name: page.entry.name, page: page.id, reason: .notInHistory(error)))
            }
        }
        try files.apply(plan.changes)
        pageList = notebook.pageList
        return problems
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
    /// Goes on under another id, because another device has recognized this notebook as a duplicate and renamed it.
    func adopt(_ id: NotebookID, by device: DeviceID) throws(StoreError) {
        do {
            let versions = try reader.readFolder(files, pages: [])
            guard let current = versions.pageLists.first else { throw FileError.notFound("notebook.json") }
            let renamed = current.pageList.duplicated(as: id, by: device)
            let contents = try DocumentFile.write(renamed)
            try files.apply([.write(name: current.entry.name, contents: contents, replacing: current.entry)])
            pageList = renamed
        } catch {
            throw StoreError(error)
        }
    }

    /// Merges the shared notebook with this one, saves the result here, and then writes what the shared one lacks.
    ///
    /// Others can save while this waits for the shared notebook.
    public func exchange(with shared: any NotebookFiles) async throws(StoreError) -> ChangeReport {
        var report = ChangeReport()
        for attempt in 0..<Self.attempts {
            do {
                try await exchange(with: shared, report: &report)
                return report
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

    private func exchange(with shared: any NotebookFiles, report: inout ChangeReport) async throws {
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
            let offered = theirs.assets.merging(theirs.conflictAssets) { current, _ in current }
            let newAssets = offered.filter { name, entry in
                mine.assets[name] == nil && assets[name] == nil && !damagedAssets.contains(entry)
            }
            if pages.isEmpty, newAssets.isEmpty { break }
            for version in pages {
                theirPages[version.entry] = try await NotebookReader.page(version, from: shared)
            }
            for (name, entry) in newAssets {
                assets[name] = try await downloads.copy(name, entry, from: shared)
                if assets[name] == nil { damagedAssets.insert(entry) }
            }
            mine = try reader.readFolder(files)
        }

        let savesBefore = saves
        let changes = try merge(mine, with: theirs, theirPages, assets, report: &report)
        if !changes.isEmpty {
            try await shared.apply(changes)
        }
        if saves == savesBefore, !report.problems.contains(where: \.keepsSomethingUnsent), hasUnsentChanges {
            try FileManager.default.removeItem(at: unsentMark)
        }
    }

    /// Merges both sides and saves the result here. Returns what the shared notebook lacks.
    ///
    /// Nobody else can save while this runs, because it doesn't wait for anything.
    private func merge(
        _ mine: NotebookVersions,
        with theirs: NotebookVersions,
        _ theirPages: [FileEntry: Page],
        _ assets: [AssetName: URL],
        report: inout ChangeReport
    ) throws -> [FileChange] {
        let merge = SideMerge(mine: mine, theirs: theirs)
        let myPages = try load(SideMerge.changed(in: mine, unchanged: merge.unchanged))
        let savedList = mine.pageLists.first?.pageList ?? pageList
        let (merged, notes) = try merge.merged(myPages: myPages, theirPages: theirPages, pageList: savedList)
        let missingAssets = mine.assets.mapValues { files.url.appending(path: $0.name) }
            .merging(assets) { own, _ in own }
            .filter { theirs.assets[$0.key] == nil }
        let plan = ChangePlan(
            from: theirs,
            loaded: theirPages,
            to: merged,
            assets: missingAssets.map { ($0, $1) }
        )
        if !plan.changes.isEmpty {
            try markUnsent()
        }
        let ownProblems = try write(
            merged,
            over: mine,
            loaded: myPages,
            assets: assets.map { ($0, $1) },
            keepsEveryVersion: true
        )

        let before = Dictionary(myPages.values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        report.changedPages.formUnion(merged.pages.filter { before[$0.key] != $0.value }.keys)
        report.notes += notes.filter { !report.notes.contains($0) }
        report.problems = mine.problems + ownProblems + theirs.problems + plan.problems + assetProblems(of: theirs)
        return plan.changes
    }

    private func assetProblems(of versions: NotebookVersions) -> [FileProblem] {
        versions.assets.values.filter(damagedAssets.contains).map {
            FileProblem(name: $0.name, page: nil, reason: .damagedAsset)
        }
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
        guard let id = versions.pageLists.first?.pageList.id else {
            // Pages don't say which notebook they belong to. This can be another one that hasn't arrived completely.
            throw Self.reasonForMissingPageList(versions.problems)
        }
        guard id == pageList.id else { throw StoreError.differentNotebook }
        return versions
    }

    private static func reasonForMissingPageList(_ problems: [FileProblem]) -> any Error {
        switch problems.first(where: { $0.name == "notebook.json" })?.reason {
        case .unreadable(let error): StoreError.unreadablePageList(error)
        case .failed(let error): error
        default: FileError.notDownloaded("notebook.json")
        }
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
            default: .file(FileError(error, name: ""))
            }
    }
}

extension FileError {
    var isChanged: Bool {
        if case .changed = self { true } else { false }
    }

    /// Keeps a `FileError`, and translates errors of Foundation.
    init(_ error: any Error, name: String) {
        if let error = error as? FileError {
            self = error
            return
        }
        switch error {
        case is DocumentError: self = .changed(name)
        case CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile: self = .notFound(name)
        case CocoaError.fileWriteOutOfSpace: self = .diskFull
        case CocoaError.fileWriteFileExists: self = .changed(name)
        default: self = .failed(name: name, code: Int32(clamping: (error as NSError).code))
        }
    }
}
