import Foundation
import NotebookFormat
import NotebookStore
import Testing

@testable import NotebookEditing

/// A folder with a library, and the private copies of two devices.
@MainActor
private final class Setting {
    static let place = NotebookReference(title: "Notes")
    let folder = FileManager.default.temporaryDirectory.appending(path: "NotebookEditingTests-\(UUID().uuidString)")
    let location: FolderLocation

    init() throws {
        let root = folder.appending(path: "Library")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        location = FolderLocation(root)
    }

    deinit {
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            print("could not remove \(folder.path): \(error)")
        }
    }

    func library(_ device: String) -> Library {
        Library(location, privateCopies: folder.appending(path: device))
    }

    /// Creates the notebook if it doesn't exist yet, and opens it.
    func session(_ device: String = "one", timing: NotebookSession.Timing = .slow) async throws -> NotebookSession {
        let library = library(device)
        let new = Notebook.new(size: .letter, pattern: .ruled, by: DeviceID(value: 1))
        let exists = await location.exists(Self.place)
        let notebook = try await exists ? library.openNotebook(Self.place) : library.create(new, as: Self.place)
        let session = await NotebookSession(notebook, in: library, timing: timing)
        for page in session.pageList.pages {
            await session.load(page)
        }
        return session
    }
}

extension NotebookSession.Timing {
    /// Never saves or exchanges by itself during a test.
    fileprivate static var slow: Self {
        var timing = Self()
        timing.pause = .seconds(1000)
        timing.longestWait = .seconds(1000)
        timing.exchangeInterval = .seconds(1000)
        return timing
    }
}

private func stroke(_ number: UInt32, x: Double = 100, y: Double = 100) throws -> Stroke {
    let points = [StrokePoint(x: x, y: y, width: 2), StrokePoint(x: x + 20, y: y + 20, width: 2)]
    return try #require(Stroke(id: StrokeID(value: number), ink: .pen, color: .black, points: points))
}

extension NotebookSession {
    fileprivate func notes(on page: PageID? = nil) throws -> InkLayer {
        let id = try page ?? #require(pageList.pages.first)
        return try #require(pages[id]?.loaded?.layer(forHighlights: false))
    }

    fileprivate func write(_ stroke: Stroke, on page: PageID? = nil) throws {
        let id = try page ?? #require(pageList.pages.first)
        #expect(perform(.ink(id, [.adding(stroke, to: try notes(on: id))])))
    }

    fileprivate func ids(on page: PageID? = nil) throws -> [UInt32] {
        try notes(on: page).strokes.map(\.id.value)
    }
}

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
        #expect(try await setting.session().pages[id] == .missing)
    }

    @Test func newPagesLookLikeTheOneBefore() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        session.addPage(after: first)
        let pages = session.pageList.pages.compactMap { session.pages[$0]?.loaded }
        #expect(pages[1].contents.background == pages[0].contents.background)
        #expect(pages[1].layers.map(\.isForHighlights) == [true, false])
        #expect(PaperSize.usual(in: Locale(identifier: "en_US")) == .letter)
        #expect(PaperSize.usual(in: Locale(identifier: "de_DE")) == .a4)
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
