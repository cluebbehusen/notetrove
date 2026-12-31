import NotebookFormat
import NotebookStore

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

    /// Gets what others have changed. While something is waiting here, the next regular exchange does that.
    public func exchangeIfIdle() async {
        guard !isWaitingToSync, !hasUnsavedChanges else { return }
        await exchange()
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

    /// How long to wait for the end of a stroke before a notebook closes.
    private static let longestStroke = Duration.seconds(2)

    /// Waits until nothing is being drawn, and all of it is here. Undo and changes of what is shown come after that.
    public func waitForPen(until end: ContinuousClock.Instant? = nil) async {
        while isPenDown, end.map({ ContinuousClock.now < $0 }) ?? true, !Task.isCancelled {
            do {
                try await Task.sleep(for: .milliseconds(5))
            } catch {
                break
            }
        }
    }

    /// Saves everything, including a stroke whose last values are still on their way.
    ///
    /// Returns `false` if something couldn't be saved. The notebook has to stay open then, because its changes only
    /// exist here.
    public func finishWriting() async -> Bool {
        finishTyping?()
        await save()
        await waitForPen(until: .now + Self.longestStroke)
        if isPenDown { finishStroke?() }
        isPenDown = false
        await save()
        return !hasUnsavedChanges
    }

    /// Saves, exchanges, and gives the notebook back to the library. Returns `false` if something couldn't be saved.
    public func close() async -> Bool {
        guard await finishWriting() else { return false }
        await exchange()
        saveTask?.cancel()
        await library.close(notebook)
        return true
    }

    public func dismissNotes() {
        notes = []
    }

    /// Shows what a merge has changed. A page with unsaved changes stays as it is, and the next save merges it.
    func absorb(_ report: ChangeReport) async {
        problems = report.problems
        notes += report.notes.filter { !notes.contains($0) }
        await replacePageList()
        for page in report.changedPages {
            await replace(page)
        }
        if report.notes.contains(where: \.needsNewDevice) {
            await renewDevice()
        }
    }

    /// Shows the page list that a merge has made. A page that was deleted elsewhere stays until the pen is up, because what
    /// is being drawn on it would be lost.
    func replacePageList() async {
        let list = await notebook.copy.pageList
        isPageListPostponed = isBusy
        if !isBusy, !unsaved.includesPageList { show(list) }
    }

    private func show(_ list: PageList) {
        if list.pages != pageList.pages {
            history.forgetPageList()
        }
        pageList = list
        // Undoing something on a page that was deleted elsewhere would bring it back.
        for page in pages.keys where !list.pages.contains(page) && !unsaved.pages.contains(page) {
            pages[page] = nil
            history.forget(page)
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
