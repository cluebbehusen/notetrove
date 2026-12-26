import Foundation
public import NotebookFormat
public import NotebookStore
public import Observation

/// A notebook that someone is working on.
///
/// It owns the pages in memory and is the only one that changes them. Changes are saved into the private copy shortly
/// after they are made, and exchanged with the library from time to time.
@MainActor
@Observable
public final class NotebookSession {
    public struct Timing: Sendable {
        /// How long to wait for further changes before saving.
        var pause = Duration.seconds(1)
        /// How long to wait at most while someone keeps writing.
        var longestWait = Duration.seconds(5)
        var exchangeInterval = Duration.seconds(12)

        public init() {}
    }

    public private(set) var pageList: PageList
    public private(set) var pages: [PageID: PagePresentation] = [:]
    /// Results of merges that the person hasn't seen yet.
    public private(set) var notes: [MergeNote] = []
    public private(set) var problems: [FileProblem] = []
    /// Why the last attempt to save has failed. The changes are still in memory, and saving is tried again.
    public private(set) var saveError: StoreError?
    /// Why the last exchange with the library has failed.
    public private(set) var exchangeError: StoreError?
    /// Whether the library lacks something that is saved here.
    public private(set) var isWaitingToSync = false
    /// While someone is drawing, pages aren't replaced.
    public var isPenDown = false {
        didSet {
            guard !isPenDown, !postponedPages.isEmpty else { return }
            let pages = postponedPages
            postponedPages = []
            Task {
                for page in pages {
                    await replace(page)
                }
            }
        }
    }

    private let library: Library
    private let timing: Timing
    @ObservationIgnored private var notebook: OpenNotebook
    private var history = ChangeHistory()
    private var unsaved = UnsavedChanges()
    /// Pages with a new version from another device that waits until the pen is up.
    @ObservationIgnored private var postponedPages: Set<PageID> = []
    @ObservationIgnored private var firstUnsavedChange: ContinuousClock.Instant?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var isSaving = false
    @ObservationIgnored private var failedSaves = 0

    public init(_ notebook: OpenNotebook, in library: Library, timing: Timing = Timing()) async {
        self.notebook = notebook
        self.library = library
        self.timing = timing
        pageList = await notebook.copy.pageList
        isWaitingToSync = await notebook.copy.hasUnsentChanges
    }

    public var canUndo: Bool { !history.undoSteps.isEmpty }
    public var canRedo: Bool { !history.redoSteps.isEmpty }
    public var hasUnsavedChanges: Bool { !unsaved.isEmpty }
}

// MARK: - Pages

extension NotebookSession {
    /// Loads a page that is about to be seen.
    public func load(_ page: PageID) async {
        guard pages[page] == nil else { return }
        pages[page] = .loading
        await reload(page)
    }

    /// Frees the memory of pages that are far away, unless they have unsaved changes.
    public func unloadPages(except visible: Set<PageID>) {
        for page in pages.keys where !visible.contains(page) && !unsaved.pages.contains(page) {
            pages[page] = nil
        }
    }

    private func reload(_ page: PageID) async {
        let presentation = await PagePresentation.make(from: notebook.copy.page(page))
        guard !unsaved.pages.contains(page), pages[page] != nil else { return }
        // Someone can have put the pen down while the page was read.
        if isPenDown, pages[page]?.loaded != nil {
            postponedPages.insert(page)
        } else {
            pages[page] = presentation
        }
    }

    /// Shows the version of a page that a merge has made. Its undo steps don't describe it anymore.
    private func replace(_ page: PageID) async {
        guard !unsaved.pages.contains(page) else { return }
        await reload(page)
        if !postponedPages.contains(page) {
            history.forget(page)
        }
    }

    /// Adds an empty page that looks like the one before it.
    public func addPage(after page: PageID) {
        guard let index = pageList.pages.firstIndex(of: page), let model = pages[page]?.loaded else { return }
        let new = Page.empty(
            width: model.page.width,
            height: model.page.height,
            background: model.contents.background
        )
        perform(.insertPage(new, index: index + 1))
    }
}

// MARK: - Changes

extension NotebookSession {
    /// Makes a change that can be undone. Returns whether it was possible.
    @discardableResult
    public func perform(_ change: NotebookChange) -> Bool {
        guard let inverse = apply(change) else { return false }
        history.record(inverse: inverse)
        return true
    }

    /// Takes back the latest change, and returns the page it was on.
    @discardableResult
    public func undo() async -> PageID? {
        await prepare(history.undoSteps.last)
        guard let page = history.undoSteps.last?.page else { return nil }
        var history = history
        let isDone = history.undo(apply)
        self.history = history
        return isDone ? page : nil
    }

    /// Makes a change again that was taken back, and returns the page it was on.
    @discardableResult
    public func redo() async -> PageID? {
        await prepare(history.redoSteps.last)
        guard let page = history.redoSteps.last?.page else { return nil }
        var history = history
        let isDone = history.redo(apply)
        self.history = history
        return isDone ? page : nil
    }

    /// The page of a change can have been unloaded since.
    private func prepare(_ change: NotebookChange?) async {
        guard let change, pageList.pages.contains(change.page) else { return }
        await load(change.page)
    }

    /// Makes a change and returns the one that takes it back.
    private func apply(_ change: NotebookChange) -> NotebookChange? {
        let inverse: NotebookChange? =
            switch change {
            case .ink(let page, let changes): applyInk(changes, to: page)
            case .insertPage(let page, let index): insert(page, at: index)
            case .deletePage(let page): delete(page)
            case .movePage(let page, let index): move(page, to: index)
            }
        if inverse != nil {
            scheduleSave()
        }
        return inverse
    }

    private func applyInk(_ changes: [InkChange], to id: PageID) -> NotebookChange? {
        guard var page = pages[id]?.loaded else { return nil }
        do {
            for change in changes {
                try page.apply(change)
            }
        } catch {
            return nil
        }
        pages[id] = .ready(page)
        unsaved.add(id, isReduced: changes.contains { !$0.removed.isEmpty })
        return .ink(id, changes.reversed().map(\.inverse))
    }

    private func insert(_ page: Page, at index: Int) -> NotebookChange? {
        guard !pageList.pages.contains(page.id) else { return nil }
        pageList.pages.insert(page.id, at: min(max(index, 0), pageList.pages.count))
        unsaved.includesPageList = true
        pages[page.id] = .ready(LoadedPage(page))
        unsaved.add(page.id, isReduced: false)
        return .deletePage(page.id)
    }

    /// A notebook keeps at least one page.
    private func delete(_ id: PageID) -> NotebookChange? {
        guard pageList.pages.count > 1, let index = pageList.pages.firstIndex(of: id),
            let page = pages[id]?.loaded?.page
        else { return nil }
        var part = Notebook(pageList: pageList, pages: [id: page])
        part.deletePage(id, by: notebook.device, at: Date().formatted(.iso8601))
        pageList = part.pageList
        unsaved.includesPageList = true
        pages[id] = nil
        unsaved.remove(id)
        return .insertPage(page, index: index)
    }

    private func move(_ id: PageID, to index: Int) -> NotebookChange? {
        guard let old = pageList.pages.firstIndex(of: id) else { return nil }
        pageList.pages.remove(at: old)
        pageList.pages.insert(id, at: min(max(index, 0), pageList.pages.count))
        unsaved.includesPageList = true
        return .movePage(id, index: old)
    }
}

// MARK: - Saving

extension NotebookSession {
    private func scheduleSave() {
        let now = ContinuousClock.now
        let first = firstUnsavedChange ?? now
        firstUnsavedChange = first
        let retryPause = timing.pause * (1 << min(failedSaves, 5))
        let wait = failedSaves > 0 ? retryPause : min(timing.pause, first + timing.longestWait - now)
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do {
                try await Task.sleep(for: max(wait, .zero))
            } catch {
                return
            }
            await self?.save()
        }
    }

    /// Saves everything now, for example because the app goes to the background.
    public func save() async {
        guard hasUnsavedChanges, !isSaving else { return }
        isSaving = true
        firstUnsavedChange = nil
        let order = unsaved.savingOrder
        let revisions = order.reduce(into: [:]) { $0[$1] = pages[$1]?.loaded?.revision }
        let versions = order.compactMap(nextVersion)
        if unsaved.includesPageList {
            pageList.clock = pageList.clock.advanced(by: notebook.device)
        }
        let savedList = unsaved.includesPageList ? pageList : nil
        do {
            let report = try await notebook.copy.save(versions, pageList: savedList)
            finishSaving(versions, revisions, savedList, report.problems)
            await absorb(report)
        } catch {
            saveError = error
            failedSaves += 1
        }
        isSaving = false
        isWaitingToSync = await notebook.copy.hasUnsentChanges
        if hasUnsavedChanges {
            scheduleSave()
        }
    }

    /// The page as it will be saved. Its clock says that this device has changed it.
    private func nextVersion(of id: PageID) -> Page? {
        guard var loaded = pages[id]?.loaded else { return nil }
        let part = Notebook(pageList: pageList, pages: [:])
        loaded.setClock(part.nextClock(of: loaded.page, editedBy: notebook.device))
        pages[id] = .ready(loaded)
        return loaded.page
    }

    /// Someone may have gone on writing while the pages were saved. Those pages stay unsaved.
    private func finishSaving(
        _ versions: [Page],
        _ revisions: [PageID: Int],
        _ savedList: PageList?,
        _ problems: [FileProblem]
    ) {
        let failed = Set(problems.compactMap(\.page))
        let isPageListSaved = !problems.contains { $0.name == "notebook.json" }
        for page in versions where !failed.contains(page.id) {
            guard pages[page.id]?.loaded?.revision == revisions[page.id] else { continue }
            unsaved.remove(page.id)
        }
        if savedList == pageList, isPageListSaved {
            unsaved.includesPageList = false
        }
        saveError = nil
        failedSaves = failed.isEmpty && isPageListSaved ? 0 : failedSaves + 1
    }
}

// MARK: - Exchange

extension NotebookSession {
    /// Keeps the notebook in step with the library for as long as it is open.
    public func run() async {
        await exchange()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self] in await self?.exchangeRegularly() }
            group.addTask { [weak self] in await self?.exchangeAfterChanges() }
        }
    }

    private func exchangeRegularly() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: timing.exchangeInterval)
            } catch {
                return
            }
            if isWaitingToSync || hasUnsavedChanges || exchangeError != nil {
                await exchange()
            }
        }
    }

    private func exchangeAfterChanges() async {
        for await change in library.location.changes {
            do {
                let place = try await library.place(of: notebook)
                guard change == nil || change == place else { continue }
                await exchange()
            } catch {
                exchangeError = .file(FileError.failed(name: "record.json", code: 0))
            }
        }
    }

    /// Saves, and then exchanges the notebook with the library.
    public func exchange() async {
        guard !isPenDown else { return }
        await save()
        do {
            let report = try await library.exchange(notebook)
            exchangeError = nil
            await absorb(report)
        } catch {
            exchangeError = error as? StoreError ?? .file(.failed(name: "", code: 0))
        }
        isWaitingToSync = await notebook.copy.hasUnsentChanges
    }

    /// Saves, exchanges, and gives the notebook back to the library.
    ///
    /// Returns `false` if something couldn't be saved. The notebook then stays open, because its changes only exist here.
    public func close() async -> Bool {
        isPenDown = false
        await exchange()
        guard !hasUnsavedChanges else { return false }
        saveTask?.cancel()
        await library.close(notebook)
        return true
    }

    public func dismissNotes() {
        notes = []
    }

    /// Shows what a merge has changed. A page with unsaved changes stays as it is, and the next save merges it.
    private func absorb(_ report: ChangeReport) async {
        problems = report.problems
        notes += report.notes.filter { !notes.contains($0) }
        if !unsaved.includesPageList {
            pageList = await notebook.copy.pageList
        }
        for page in report.changedPages {
            await replace(page)
        }
        if report.notes.contains(where: \.needsNewDevice) {
            await renewDevice()
        }
    }

    private func renewDevice() async {
        do {
            notebook = try await library.renewDevice(of: notebook)
        } catch {
            exchangeError = .file(.failed(name: "device", code: 0))
        }
    }
}

extension MergeNote {
    fileprivate var needsNewDevice: Bool {
        if case .madeAgain = self { true } else { false }
    }
}
