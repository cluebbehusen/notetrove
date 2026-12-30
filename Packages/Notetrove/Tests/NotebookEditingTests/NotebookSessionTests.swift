import Foundation
import NotebookFormat
import NotebookStore
import Testing

@testable import NotebookEditing

@MainActor
@Suite struct NotebookSessionTests {
    private let setting: Setting

    init() throws {
        setting = try Setting()
    }

    // MARK: Undo

    @Test func everyChangeCanBeUndoneAndMadeAgain() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        try session.write(try stroke(1))
        try session.write(try stroke(2))
        let moved = try stroke(1, x: 300).copy(as: StrokeID(value: 1))
        let layer = try session.notes()
        let change = try #require(
            InkChange.replacing([StrokeID(value: 1): [moved], StrokeID(value: 2): []], in: layer)
        )
        #expect(session.perform(.ink(first, [change])))
        session.addPage(after: first)
        let second = session.pageList.pages[1]
        #expect(session.perform(.movePage(second, index: 0)))
        #expect(session.perform(.deletePage(first)))
        #expect(session.pageList.pages == [second])

        var states: [[PageID]] = []
        while session.canUndo {
            await session.undo()
            states.append(session.pageList.pages)
        }
        #expect(states == [[second, first], [first, second], [first], [first], [first], [first]])
        #expect(try session.ids().isEmpty)
        while session.canRedo {
            await session.redo()
        }
        #expect(session.pageList.pages == [second])
        await session.undo()
        await session.undo()
        await session.undo()
        #expect(try session.notes().strokes == [moved])
        await session.undo()
        #expect(try session.ids() == [1, 2])
    }

    /// The eraser removes one stroke after the other, and one undo brings all of them back.
    @Test func joinedChangesAreUndoneTogether() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        for number in 1...3 {
            try session.write(try stroke(UInt32(number)))
        }
        for number in [2, 1, 3] {
            let change = InkChange.replacing([StrokeID(value: UInt32(number)): []], in: try session.notes())
            #expect(session.perform(.ink(first, [try #require(change)]), joinsLast: number != 2))
        }
        #expect(try session.ids().isEmpty)
        await session.undo()
        #expect(try session.ids() == [1, 2, 3])
        await session.redo()
        #expect(try session.ids().isEmpty)

        await session.undo()
        session.addPage(after: first)
        try session.write(try stroke(4))
        let page = session.pageList.pages[1]
        #expect(session.perform(.ink(page, [.adding(try stroke(5), to: try session.notes(on: page))]), joinsLast: true))
        await session.undo()
        #expect(try session.ids().contains(4))
    }

    /// Someone can undo with the keyboard while the eraser is still down.
    @Test func afterAnUndoNothingIsJoined() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        try session.write(try stroke(1))
        try session.write(try stroke(2))
        func erase(joinsLast: Bool) throws {
            let change = try #require(InkChange.replacing([StrokeID(value: 1): []], in: try session.notes()))
            #expect(session.perform(.ink(first, [change]), joinsLast: joinsLast))
        }
        try erase(joinsLast: false)
        await session.undo()
        try erase(joinsLast: true)
        #expect(try session.ids() == [2])
        await session.undo()
        #expect(try session.ids() == [1, 2])
    }

    @Test func aNewChangeEndsRedoing() async throws {
        let session = try await setting.session()
        try session.write(try stroke(1))
        await session.undo()
        #expect(session.canRedo)
        try session.write(try stroke(2))
        #expect(!session.canRedo)
        #expect(try session.ids() == [2])
    }

    @Test func impossibleChangesAreRefused() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        let layer = try session.notes()
        let gone = InkChange(layer: layer.index, removed: [.init(index: 0, stroke: try stroke(1))], inserted: [])
        #expect(!session.perform(.ink(first, [gone])))
        let far = InkChange(layer: layer.index, removed: [], inserted: [.init(index: 5, stroke: try stroke(1))])
        #expect(!session.perform(.ink(first, [far])))
        #expect(!session.perform(.ink(first, [InkChange(layer: 9, removed: [], inserted: [])])))
        #expect(!session.perform(.ink(PageID(), [])))
        #expect(!session.perform(.deletePage(first)))
        #expect(!session.perform(.movePage(PageID(), index: 0)))
        #expect(
            !session.perform(
                .insertPage(Page.empty(width: 1, height: 1, background: Background()).with(first), index: 0)
            )
        )
        #expect(InkChange.replacing([StrokeID(value: 9): []], in: layer) == nil)
        #expect(!session.canUndo)
        #expect(!session.hasUnsavedChanges)
    }

    @Test func thePaperOfANotebookIsSavedAndCanBeUndone() async throws {
        let session = try await setting.session()
        #expect(session.perform(.paper(isAlwaysLight: true)))
        #expect(!session.perform(.paper(isAlwaysLight: true)))
        #expect(await session.undo() == nil)
        #expect(!session.pageList.isAlwaysLight)
        await session.redo()
        #expect(await session.close())
        #expect(try await setting.session().pageList.isAlwaysLight)
    }

    // MARK: Saving

    @Test func changesSurviveClosingAndOpening() async throws {
        let session = try await setting.session()
        try session.write(try stroke(1))
        session.addPage(after: try #require(session.pageList.pages.first))
        try session.write(try stroke(2), on: session.pageList.pages[1])
        #expect(await session.close())
        #expect(!session.hasUnsavedChanges)

        let again = try await setting.session()
        #expect(again.pageList.pages == session.pageList.pages)
        #expect(try again.ids() == [1])
        #expect(try again.ids(on: again.pageList.pages[1]) == [2])
    }

    @Test(.timeLimit(.minutes(1))) func savesByItself() async throws {
        var timing = NotebookSession.Timing.slow
        timing.pause = .milliseconds(20)
        let session = try await setting.session(timing: timing)
        try session.write(try stroke(1))
        while !session.isWaitingToSync {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!session.hasUnsavedChanges)
        #expect(try await setting.session().ids() == [1])
    }

    /// PencilKit reports a stroke a moment after the pen was lifted.
    @Test(.timeLimit(.minutes(1))) func closingWaitsForTheLastStroke() async throws {
        let session = try await setting.session()
        session.isPenDown = true
        let closing = Task { await session.close() }
        try await Task.sleep(for: .milliseconds(50))
        try session.write(try stroke(1))
        session.isPenDown = false
        #expect(await closing.value)
        #expect(try await setting.session().ids() == [1])
    }

    @Test func undoneInkDoesNotComeBackFromAnotherDevice() async throws {
        let one = try await setting.session("one")
        try one.write(try stroke(1))
        await one.exchange()
        let two = try await setting.session("two")
        #expect(try two.ids() == [1])
        await one.undo()
        await one.exchange()
        try two.write(try stroke(2, x: 400))
        await two.exchange()
        await one.exchange()
        #expect(try one.ids().contains(1) == two.ids().contains(1))
    }

    /// The changes only exist in memory then, so the notebook has to stay open.
    @Test func aNotebookThatCannotBeSavedStaysOpen() async throws {
        let session = try await setting.session()
        try session.write(try stroke(1))
        let copies = setting.folder.appending(path: "one")
        let name = try #require(try FileManager.default.contentsOfDirectory(atPath: copies.path).first)
        let pages = copies.appending(path: "\(name)/notebook/pages")
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: pages.path)
        #expect(await !session.close())
        #expect(session.saveError != nil)
        #expect(session.hasUnsavedChanges)

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pages.path)
        #expect(await session.close())
        #expect(session.saveError == nil)
        #expect(try await setting.session().ids() == [1])
    }

    // MARK: Exchange

    @Test func writingFromAnotherDeviceAppears() async throws {
        let one = try await setting.session("one")
        let two = try await setting.session("two")
        try one.write(try stroke(1))
        try two.write(try stroke(2, x: 400))
        await one.exchange()
        await two.exchange()
        await one.exchange()
        #expect(try Set(one.ids()) == [1, 2])
        #expect(try one.ids() == two.ids())
        #expect(two.notes.count == 1)
        #expect(!two.canUndo)
        two.dismissNotes()
        #expect(two.notes.isEmpty)
        #expect(!one.isWaitingToSync)
    }

    /// The other device's page must not replace what is being written.
    @Test func unsavedWritingIsMergedAndNotReplaced() async throws {
        let one = try await setting.session("one")
        let two = try await setting.session("two")
        try one.write(try stroke(1))
        await one.exchange()
        two.isPenDown = true
        await two.exchange()
        #expect(try two.ids().isEmpty)
        try two.write(try stroke(2, x: 400))
        two.isPenDown = false
        await two.exchange()
        #expect(try Set(two.ids()) == [1, 2])
    }

    @Test(.timeLimit(.minutes(1))) func changesInTheLibraryArriveByThemselves() async throws {
        let one = try await setting.session("one")
        let two = try await setting.session("two")
        setting.location.resume()
        defer { setting.location.pause() }
        let running = Task { await two.run() }
        defer { running.cancel() }
        try one.write(try stroke(1))
        await one.exchange()
        // Changes through the same location aren't reported, so another program has to touch the notebook.
        let list = setting.folder.appending(path: "Library/Notes.notetrove/notebook.json")
        while try two.ids().isEmpty {
            try await FileCoordinatorTouch.touch(list)
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(try two.ids() == [1])
    }

    @Test func aLibraryThatIsGoneIsReported() async throws {
        let session = try await setting.session()
        try FileManager.default.removeItem(at: setting.folder.appending(path: "Library/Notes.notetrove"))
        try session.write(try stroke(1))
        await session.exchange()
        #expect(session.exchangeError == .sharedNotebookIsGone)
        #expect(!session.hasUnsavedChanges)
        #expect(session.isWaitingToSync)
    }

    /// An exchange can start just before the pen touches the page.
    @Test(.timeLimit(.minutes(1))) func aPageIsNotReplacedUnderThePen() async throws {
        let one = try await setting.session("one")
        let two = try await setting.session("two")
        try one.write(try stroke(1))
        await one.exchange()
        async let exchange: Void = two.exchange()
        await Task.yield()
        two.isPenDown = true
        await exchange
        #expect(try two.ids().isEmpty)
        two.isPenDown = false
        // On a busy computer, the pen can be down before the exchange has begun, and then the next one brings the page.
        await two.exchange()
        while try two.ids().isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(try two.ids() == [1])
    }

    /// Someone can have scrolled away from the change.
    @Test func changesOnUnloadedPagesCanBeUndone() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        try session.write(try stroke(1))
        session.addPage(after: first)
        await session.save()
        session.unloadPages(except: [])
        #expect(session.pages.isEmpty)
        await session.undo()
        #expect(session.pageList.pages == [first])
        #expect(await session.undo() == first)
        #expect(try session.ids().isEmpty)
        await session.save()
        session.unloadPages(except: [])
        #expect(await session.redo() == first)
        #expect(try session.ids() == [1])
    }

    @Test func aPageListThatCannotBeSavedKeepsTheNotebookOpen() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        session.addPage(after: first)
        await session.save()
        let copies = setting.folder.appending(path: "one")
        let name = try #require(try FileManager.default.contentsOfDirectory(atPath: copies.path).first)
        try Data().write(to: copies.appending(path: "\(name)/notebook/notebook.json"))
        #expect(session.perform(.movePage(first, index: 1)))
        #expect(await !session.close())
        #expect(session.hasUnsavedChanges)
        #expect(session.pageList.pages.last == first)
    }

    // MARK: Pages

    @Test func farPagesAreUnloadedUnlessTheyHaveChanges() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        session.addPage(after: first)
        let second = session.pageList.pages[1]
        session.unloadPages(except: [])
        #expect(Set(session.pages.keys) == [second])
        await session.save()
        session.unloadPages(except: [])
        #expect(session.pages.isEmpty)
        #expect(await session.preview(of: first).loaded?.page.id == first)
        #expect(session.pages.isEmpty)
        await session.load(first)
        #expect(session.pages[first]?.loaded?.isEditable == true)
    }

    @Test func missingAndDamagedPagesSaySo() async throws {
        let session = try await setting.session()
        #expect(await session.close())
        let copies = setting.folder.appending(path: "one")
        let name = try #require(try FileManager.default.contentsOfDirectory(atPath: copies.path).first)
        let id = try #require(session.pageList.pages.first)
        let file = copies.appending(path: "\(name)/notebook/pages/\(id).json.gz")
        try Data().write(to: file)
        #expect(try await setting.session().pages[id] == .unusable(.unreadable(.empty)))
        try FileManager.default.removeItem(at: file)
        let incomplete = try await setting.session()
        #expect(incomplete.pages[id] == .missing)
        #expect(await incomplete.preview(of: id) == .missing)
        incomplete.addPage(after: id)
        #expect(incomplete.pages[incomplete.pageList.pages[1]]?.loaded?.isEditable == true)
    }

    @Test func newPagesLookLikeTheOneBefore() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        session.addPage(after: first)
        let pages = session.pageList.pages.compactMap { session.pages[$0]?.loaded }
        #expect(pages[1].contents.background == pages[0].contents.background)
        #expect(pages[1].layers.map(\.isForHighlights) == [true, false])
    }
}

extension Page {
    /// The same page under an id that is already taken.
    fileprivate func with(_ id: PageID) -> Page {
        Page(id: id, width: width, height: height, items: items)
    }
}

/// Changes a file as another program would.
private enum FileCoordinatorTouch {
    @concurrent
    static func touch(_ url: URL) async throws {
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .contentIndependentMetadataOnly, error: &error) {
            url in
            do {
                try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
            } catch {
                print("could not touch \(url.path): \(error)")
            }
        }
        if let error { throw error }
    }
}
