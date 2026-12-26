import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookStore

private let first = PageID.numbered(1)
private let left = stroke(10, x: 100, y: 100)
private let right = stroke(11, x: 300, y: 100)

@Suite struct LibraryTests {
    private let test: TestFolder
    private let location: FolderLocation
    private let library: Library
    private let mechanics = NotebookReference(title: "Mechanics", folder: "Physics")

    init() throws {
        test = try TestFolder()
        let root = test.url.appending(path: "Library")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        location = FolderLocation(root)
        library = Library(location, privateCopies: test.url.appending(path: "Private"))
    }

    /// The library of another device that shares the folder.
    private var otherLibrary: Library {
        Library(location, privateCopies: test.url.appending(path: "Other"))
    }

    private func createMechanics() async throws -> OpenNotebook {
        try await location.addFolder("Physics")
        return try await library.create(notebook(1, 2), as: mechanics)
    }

    private func write(_ stroke: JSONValue, in notebook: OpenNotebook) async throws {
        let device = notebook.device
        try await notebook.copy.edit { $0.write(stroke, on: first, by: device) }
    }

    private func exchange(_ notebook: OpenNotebook, _ reference: NotebookReference) async throws {
        _ = try await notebook.copy.exchange(with: location.files(of: reference))
    }

    @Test func listsFoldersAndNotebooks() async throws {
        _ = try await createMechanics()
        try test.put([1], "Library/notes.txt")
        #expect(try await location.items(in: "") == [.folder(path: "Physics")])
        let items = try await location.items(in: "Physics")
        guard case .notebook(let reference, _)? = items.first, items.count == 1 else {
            Issue.record("wrong items: \(items)")
            return
        }
        #expect(reference == mechanics)
        #expect(reference.title == "Mechanics")
        #expect(reference.folder == "Physics")
        #expect(NotebookReference(title: "Notes").folder.isEmpty)
    }

    @Test func twoDevicesShareANotebook() async throws {
        let mine = try await createMechanics()
        let theirs = try await otherLibrary.openNotebook(mechanics)
        #expect(mine.device != theirs.device)
        try await write(left, in: mine)
        try await write(right, in: theirs)
        #expect(try await library.unsentNotebooks() == [mechanics])
        try await exchange(mine, mechanics)
        try await exchange(theirs, mechanics)
        try await exchange(mine, mechanics)
        #expect(try await library.unsentNotebooks().isEmpty)
        #expect(try await mine.copy.notebook == theirs.copy.notebook)
        #expect(try await mine.copy.notebook.strokeIDs.count == 2)
    }

    @Test func previewsShowTheLatestEdits() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        #expect(try await library.preview(of: mechanics).strokeCount == 1)
        let other = otherLibrary
        #expect(try await other.preview(of: mechanics).strokeCount == 0)
        #expect(try await other.preview(of: mechanics).pageList.pages.count == 2)

        try test.put([], "Library/\(mechanics.path)/pages/\(first).json.gz")
        #expect(try await other.preview(of: mechanics).firstPage == .unusable(.unreadable(.empty)))
        try FileManager.default.removeItem(
            at: test.url.appending(path: "Library/\(mechanics.path)/pages/\(first).json.gz")
        )
        #expect(try await other.preview(of: mechanics).firstPage == .missing)
        await #expect(throws: FileError.self) { try await other.preview(of: NotebookReference(title: "Other")) }
    }

    @Test func previewsOfClosedNotebooksShowWhatOthersWrote() async throws {
        let mine = try await createMechanics()
        await library.close(mine)
        let theirs = try await otherLibrary.openNotebook(mechanics)
        let before = try await modified(mechanics)
        try await write(left, in: theirs)
        try await exchange(theirs, mechanics)
        #expect(try await library.preview(of: mechanics).strokeCount == 1)
        #expect(try await modified(mechanics) > before)

        // The private copy hasn't been opened since, but it is better than nothing.
        try test.put([], "Library/\(mechanics.path)/notebook.json")
        #expect(try await library.preview(of: mechanics).strokeCount == 0)
    }

    /// A page list that is damaged, or that has arrived only in part, must not lock anyone out of their own writing.
    @Test func aDamagedPageListInTheLibraryDoesNotPreventOpening() async throws {
        await library.close(try await createMechanics())
        let list = test.url.appending(path: "Library/\(mechanics.path)/notebook.json")
        let original = try Data(contentsOf: list)
        try test.put([], "Library/\(mechanics.path)/notebook.json")

        let notebook = try await library.openNotebook(mechanics)
        try await write(left, in: notebook)
        do {
            let report = try await library.exchange(notebook)
            #expect(!report.problems.isEmpty)
        } catch {
            #expect(error as? StoreError == .unreadablePageList(.empty))
        }
        #expect(try Data(contentsOf: list).isEmpty)
        #expect(try await library.unsentNotebooks() == [mechanics])
        await #expect(throws: StoreError.unreadablePageList(.empty)) {
            try await otherLibrary.openNotebook(mechanics)
        }

        try original.write(to: list)
        _ = try await library.exchange(notebook)
        #expect(try await library.unsentNotebooks().isEmpty)
        #expect(try await otherLibrary.openNotebook(mechanics).copy.notebook.strokeIDs.count == 1)
    }

    private func modified(_ reference: NotebookReference) async throws -> Date {
        for case .notebook(reference, let modified) in try await location.items(in: reference.folder) {
            return modified
        }
        throw FileError.notFound(reference.path)
    }

    @Test func anExistingNotebookIsNotReplaced() async throws {
        _ = try await createMechanics()
        await #expect(throws: FileError.self) { try await library.create(notebook(1), as: mechanics) }
        #expect(try await location.items(in: "Physics").count == 1)
    }

    @Test func aNotebookIsOpenOnlyOnce() async throws {
        let one = try await createMechanics()
        let two = try await library.openNotebook(mechanics)
        #expect(one.copy === two.copy)
        await library.close(two)
        let three = try await library.openNotebook(mechanics)
        #expect(three.copy !== two.copy)
        #expect(three.device == two.device)
    }

    @Test func openingANotebookTwiceAtTheSameTimeMakesOneCopy() async throws {
        _ = try await createMechanics()
        let other = otherLibrary
        async let one = other.openNotebook(mechanics)
        async let two = other.openNotebook(mechanics)
        let copies = try await [one.copy, two.copy]
        #expect(copies[0] === copies[1])
        #expect(try PrivateCopies(url: test.url.appending(path: "Other")).records().count == 1)
    }

    @Test func aRenamedNotebookKeepsItsPrivateCopy() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        let optics = NotebookReference(title: "Optics")
        try await library.rename(mechanics, to: optics)
        #expect(try await library.openNotebook(optics).copy === notebook.copy)
        #expect(try await library.unsentNotebooks() == [optics])
    }

    @Test func aNotebookMovedInFilesKeepsItsPrivateCopy() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        let moved = NotebookReference(title: "Moved")
        try FileManager.default.moveItem(
            at: test.url.appending(path: "Library/" + mechanics.path),
            to: test.url.appending(path: "Library/" + moved.path)
        )
        #expect(try await library.openNotebook(moved).copy === notebook.copy)
    }

    @Test func aDuplicateMadeInFilesBecomesItsOwnNotebook() async throws {
        let original = try await createMechanics()
        let duplicate = NotebookReference(title: "Mechanics 2", folder: "Physics")
        try FileManager.default.copyItem(
            at: test.url.appending(path: "Library/" + mechanics.path),
            to: test.url.appending(path: "Library/" + duplicate.path)
        )
        let other = otherLibrary
        _ = try await other.openNotebook(mechanics)

        let mine = try await library.openNotebook(duplicate)
        #expect(await mine.copy.pageList.id != original.copy.pageList.id)
        try await write(left, in: mine)
        try await exchange(mine, duplicate)
        try await exchange(original, mechanics)
        #expect(try await original.copy.notebook.strokeIDs.isEmpty)
        #expect(try await other.openNotebook(duplicate).copy.notebook.strokeIDs.count == 1)
    }

    /// The first device knows the original. The second one opens the duplicate first and takes it for the original.
    @Test(arguments: [true, false])
    func devicesAgreeAboutADuplicateWhateverTheyOpenedFirst(isOpenDuringTheChange: Bool) async throws {
        _ = try await createMechanics()
        let duplicate = NotebookReference(title: "Mechanics 2", folder: "Physics")
        try FileManager.default.copyItem(
            at: test.url.appending(path: "Library/" + mechanics.path),
            to: test.url.appending(path: "Library/" + duplicate.path)
        )
        let other = otherLibrary
        var theirs = try await other.openNotebook(duplicate)
        try await write(right, in: theirs)

        let mine = try await library.openNotebook(duplicate)
        try await write(left, in: mine)
        _ = try await library.exchange(mine)
        if !isOpenDuringTheChange {
            await other.close(theirs)
            theirs = try await other.openNotebook(duplicate)
        }
        _ = try await other.exchange(theirs)
        _ = try await library.exchange(mine)
        #expect(try await mine.copy.notebook == theirs.copy.notebook)
        #expect(try await mine.copy.notebook.strokeIDs.count == 2)

        let original = try await other.openNotebook(mechanics)
        #expect(try await original.copy.notebook.strokeIDs.isEmpty)
    }

    @Test func anotherNotebookInTheSamePlaceIsNotMixedUp() async throws {
        let notebook = try await createMechanics()
        try await location.remove(mechanics)
        let other = Notebook(pageList: PageList(id: NotebookID(), pages: []), pages: [:])
        _ = try await otherLibrary.create(other, as: mechanics)
        await #expect(throws: StoreError.differentNotebook) { try await library.exchange(notebook) }
    }

    @Test func anUnreadableRecordIsAnError() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        try Data("{".utf8).write(to: notebook.folder.appending(path: "record.json"))
        await #expect(throws: DecodingError.self) { try await library.unsentNotebooks() }
        await #expect(throws: DecodingError.self) { try await library.openNotebook(mechanics) }
    }

    @Test func anUnavailableNotebookOpensFromItsPrivateCopy() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        await library.close(notebook)
        try FileManager.default.removeItem(at: test.url.appending(path: "Library/Physics"))
        let again = try await library.openNotebook(mechanics)
        #expect(try await again.copy.notebook.strokeIDs.count == 1)
        await #expect(throws: FileError.notFound("")) {
            try await library.openNotebook(NotebookReference(title: "Other"))
        }
    }

    @Test func aDeletedNotebookCanBePutBack() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        try FileManager.default.removeItem(at: test.url.appending(path: "Library/Physics"))
        await #expect(throws: StoreError.sharedNotebookIsGone) { try await exchange(notebook, mechanics) }

        let new = NotebookReference(title: "Mechanics")
        try await library.putBack(notebook, as: new)
        try await exchange(notebook, new)
        #expect(try await library.unsentNotebooks().isEmpty)
        #expect(try await location.files(of: new).strokeIDs == [StrokeID(value: 10)])
    }

    @Test func aRestoredDeviceGetsANewID() async throws {
        let notebook = try await createMechanics()
        await library.close(notebook)
        try FileManager.default.removeItem(at: notebook.folder.appending(path: "device"))
        #expect(try await library.openNotebook(mechanics).device != notebook.device)
        let renewed = try await library.renewDevice(of: notebook)
        #expect(renewed.device != notebook.device)
        #expect(try await library.openNotebook(mechanics).device == renewed.device)
    }

    @Test func cleaningUpKeepsWhatIsUnsentOrInUse() async throws {
        let copies = PrivateCopies(url: test.url.appending(path: "Private"))
        let used = try await createMechanics()
        try await exchange(used, mechanics)
        let old = NotebookReference(title: "Old")
        let unsent = NotebookReference(title: "Unsent")
        for reference in [old, unsent] {
            var new = notebook(1)
            new.pageList = PageList(id: NotebookID(), pages: [first])
            let opened = try await library.create(new, as: reference)
            if reference == unsent { try await write(left, in: opened) }
            var record = try #require(try copies.records().first { $0.record.place == reference }).record
            record.lastOpened = .distantPast
            try copies.write(record, in: opened.folder)
        }
        try FileManager.default.createDirectory(
            at: test.url.appending(path: "Private/unfinished/notebook"),
            withIntermediateDirectories: true
        )
        try await library.cleanUp()
        #expect(Set(try copies.records().map(\.record.place)) == [mechanics, unsent])
        #expect(!FileManager.default.fileExists(atPath: test.url.appending(path: "Private/unfinished").path))
    }

    @Test func removesNotebooks() async throws {
        _ = try await createMechanics()
        try await location.remove(mechanics)
        #expect(await !location.exists(mechanics))
    }

    @Test(.timeLimit(.minutes(1))) func reportsChangesOfOthers() async throws {
        _ = try await createMechanics()
        location.resume()
        defer { location.pause() }
        let other = FolderLocation(test.url.appending(path: "Library"))
        let (changes, others) = (location.changes, location.changes)
        try await other.files(of: mechanics).apply([.write(name: "notebook 2.json", contents: [1], replacing: nil)])
        for listener in [changes, others] {
            for await change in listener where change == mechanics {
                break
            }
        }
    }
}

extension NotebookPreview {
    /// `nil` if the first page can't be shown.
    fileprivate var strokeCount: Int? {
        if case .ready(let page)? = firstPage { page.strokes.count } else { nil }
    }
}
