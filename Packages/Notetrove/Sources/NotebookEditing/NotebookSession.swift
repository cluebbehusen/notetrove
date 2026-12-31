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
    public internal(set) var pageList: PageList
    public internal(set) var pages: [PageID: PagePresentation] = [:]
    /// Results of merges that the person hasn't seen yet.
    public internal(set) var notes: [MergeNote] = []
    public internal(set) var problems: [FileProblem] = []
    /// Why the last attempt to save has failed. The changes are still in memory, and saving is tried again.
    public private(set) var saveError: StoreError?
    /// Why the last exchange with the library has failed.
    public internal(set) var exchangeError: StoreError?
    /// Whether the library lacks something that is saved here.
    public internal(set) var isWaitingToSync = false
    /// Called when a notebook closes although the pen is still down. What it has drawn so far has to become a change.
    @ObservationIgnored public var finishStroke: (() -> Void)?
    /// Called before everything is saved. What is being typed has to become a change, too.
    @ObservationIgnored public var finishTyping: (() -> Void)?
    /// Whether someone is drawing, or has just finished and the change isn't here yet. Pages aren't replaced then.
    public var isPenDown = false {
        didSet { catchUp() }
    }
    /// Whether someone is typing. What others have done to the page waits, too.
    public var isTyping = false {
        didSet { catchUp() }
    }
    var isBusy: Bool { isPenDown || isTyping }

    /// Shows what others have changed in the meantime.
    private func catchUp() {
        guard !isBusy, isPageListPostponed || !postponedPages.isEmpty else { return }
        let pages = postponedPages
        postponedPages = []
        Task {
            if isPageListPostponed { await replacePageList() }
            for page in pages {
                await replace(page)
            }
        }
    }

    let library: Library
    let timing: Timing
    @ObservationIgnored var notebook: OpenNotebook
    var history = ChangeHistory()
    var unsaved = UnsavedChanges()
    /// Pages with a new version from another device that waits until the pen is up.
    @ObservationIgnored private var postponedPages: Set<PageID> = []
    @ObservationIgnored var isPageListPostponed = false
    @ObservationIgnored private var firstUnsavedChange: ContinuousClock.Instant?
    @ObservationIgnored var saveTask: Task<Void, Never>?
    @ObservationIgnored private var loads: [PageID: Task<Void, Never>] = [:]
    @ObservationIgnored private var saving: Task<Void, Never>?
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
    /// Loads a page that is about to be seen, or waits for it if it is loading already.
    public func load(_ page: PageID) async {
        if pages[page] == nil {
            pages[page] = .loading
            loads[page] = Task {
                await reload(page)
                loads[page] = nil
            }
        }
        await loads[page]?.value
    }

    /// What is on a page, for a small picture of it. The page isn't kept in memory for that.
    public func preview(of page: PageID) async -> PagePresentation {
        if let known = pages[page], known != .loading { return known }
        return await PagePresentation.make(from: notebook.copy.page(page))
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
        if isBusy, pages[page]?.loaded != nil {
            postponedPages.insert(page)
        } else {
            pages[page] = presentation
        }
    }

    /// Shows the version of a page that a merge has made. Its undo steps don't describe it anymore.
    func replace(_ page: PageID) async {
        guard !unsaved.pages.contains(page) else { return }
        await reload(page)
        if !postponedPages.contains(page) {
            history.forget(page)
        }
    }

    /// Adds an empty page with other paper than the one before it.
    public func addPage(after page: PageID, size: PaperSize, pattern: Background.Pattern.Kind) {
        insertEmptyPage(after: page, size: size, background: .new(pattern, on: size))
    }

    /// Adds an empty page with the paper of the one before it, or of any other if that one can't be read or is a canvas.
    public func addPage(after page: PageID) {
        let loaded = [page] + pageList.pages
        let model = loaded.lazy.compactMap { self.pages[$0]?.loaded }.first { !$0.page.isCanvas }
        let size = model.map { PaperSize(width: $0.page.width, height: $0.page.height) } ?? .usual(in: .current)
        var background = model?.contents.background ?? .ruled(on: size)
        // A PDF or an image belongs to its own page.
        background.asset = nil
        insertEmptyPage(after: page, size: size, background: background)
    }

    private func insertEmptyPage(after page: PageID, size: PaperSize, background: Background) {
        insert(.empty(width: size.width, height: size.height, background: background), after: page)
    }

    /// Returns the new page, or `nil` if there is no such page to add it after.
    @discardableResult
    public func addCanvas(after page: PageID) -> PageID? {
        let new = Page.emptyCanvas()
        return insert(new, after: page) ? new.id : nil
    }

    @discardableResult
    private func insert(_ new: Page, after page: PageID) -> Bool {
        guard let index = pageList.pages.firstIndex(of: page) else { return false }
        return perform(.insertPage(new, index: index + 1))
    }
}

// MARK: - Changes

extension NotebookSession {
    /// Makes a change that can be undone. Returns whether it was possible.
    ///
    /// With `joinsLast`, it is undone together with the change before it. The eraser makes many small changes on its way.
    @discardableResult
    public func perform(_ change: NotebookChange, joinsLast: Bool = false) -> Bool {
        guard let inverse = apply(change) else { return false }
        if joinsLast {
            history.extendLast(with: inverse)
        } else {
            history.record(inverse: inverse)
        }
        return true
    }

    /// Takes back the latest change, and returns the page it was on.
    @discardableResult
    public func undo() async -> PageID? {
        let count = history.undoSteps.count
        await prepare(history.undoSteps.last)
        // Someone can have written something while the page was read. It isn't what they want to take back.
        guard history.undoSteps.count == count else { return nil }
        let page = history.undoSteps.last?.mainPage
        var history = history
        let isDone = history.undo(apply)
        self.history = history
        return isDone ? page : nil
    }

    /// Makes a change again that was taken back, and returns the page it was on.
    @discardableResult
    public func redo() async -> PageID? {
        let count = history.redoSteps.count
        await prepare(history.redoSteps.last)
        guard history.redoSteps.count == count else { return nil }
        let page = history.redoSteps.last?.mainPage
        var history = history
        let isDone = history.redo(apply)
        self.history = history
        return isDone ? page : nil
    }

    /// The pages of a change can have been unloaded since.
    private func prepare(_ change: NotebookChange?) async {
        for page in change?.pages ?? [] where pageList.pages.contains(page) {
            await load(page)
        }
    }

    /// Makes a change and returns the one that takes it back.
    private func apply(_ change: NotebookChange) -> NotebookChange? {
        let inverse: NotebookChange? =
            switch change {
            case .contents(let changes): applyContents(changes)
            case .insertPage(let page, let index): insert(page, at: index)
            case .deletePage(let page): delete(page)
            case .movePage(let page, let index): move(page, to: index)
            case .paper(let isAlwaysLight): setPaper(isAlwaysLight: isAlwaysLight)
            case .cover(let name): setCover(name)
            }
        if let inverse {
            // If two pages exchanged strokes before a save, neither of them could be written first.
            scheduleSave(atOnce: inverse.pages.count > 1)
        }
        return inverse
    }

    /// Changes all of the pages or none.
    private func applyContents(_ changes: [PageID: [ContentChange]]) -> NotebookChange? {
        var changed: [PageID: LoadedPage] = [:]
        do {
            for (id, changes) in changes {
                guard var page = pages[id]?.loaded else { return nil }
                for change in changes {
                    try page.apply(change)
                }
                changed[id] = page
            }
        } catch {
            return nil
        }
        for (id, page) in changed {
            pages[id] = .ready(page)
        }
        unsaved.add(changes)
        return .contents(changes.mapValues { $0.reversed().map(\.inverse) })
    }

    private func insert(_ page: Page, at index: Int) -> NotebookChange? {
        guard !pageList.pages.contains(page.id) else { return nil }
        pageList.pages.insert(page.id, at: min(max(index, 0), pageList.pages.count))
        unsaved.includesPageList = true
        pages[page.id] = .ready(LoadedPage(page))
        unsaved.add(page.id)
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

    private func setPaper(isAlwaysLight: Bool) -> NotebookChange? {
        guard isAlwaysLight != pageList.isAlwaysLight else { return nil }
        pageList.isAlwaysLight = isAlwaysLight
        unsaved.includesPageList = true
        return .paper(isAlwaysLight: !isAlwaysLight)
    }

    private func setCover(_ name: String?) -> NotebookChange? {
        let old = pageList.cover
        guard name != old else { return nil }
        pageList.cover = name
        unsaved.includesPageList = true
        return .cover(old)
    }
}

// MARK: - Saving

extension NotebookSession {
    private func scheduleSave(atOnce: Bool = false) {
        let now = ContinuousClock.now
        let first = firstUnsavedChange ?? now
        firstUnsavedChange = first
        let retryPause = timing.pause * (1 << min(failedSaves, 5))
        let wait = failedSaves > 0 ? retryPause : min(timing.pause, first + timing.longestWait - now)
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do {
                try await Task.sleep(for: atOnce ? .zero : max(wait, .zero))
            } catch {
                return
            }
            await self?.save()
        }
    }

    /// Saves everything now. A save that is going on is finished first.
    public func save() async {
        while let saving {
            await saving.value
        }
        guard hasUnsavedChanges else { return }
        let task = Task {
            await saveChanges()
            saving = nil
        }
        saving = task
        await task.value
    }

    private func saveChanges() async {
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
