import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookStore

private let left = stroke(10, x: 100, y: 100)

@Suite struct FoldersTests: LibraryTesting {
    let test: TestFolder
    let location: FolderLocation
    let library: Library

    init() throws {
        (test, location, library) = try Self.setUp()
    }

    /// Another program, or another device, has moved something.
    private func moveInFiles(_ path: String, to target: String) throws {
        let root = test.url.appending(path: "Library")
        try FileManager.default.moveItem(at: root.appending(path: path), to: root.appending(path: target))
    }

    @Test func notebooksInARenamedFolderKeepTheirPrivateCopies() async throws {
        let notebook = try await createMechanics()
        try await location.addFolder("Physics/Labs")
        let pendulum = NotebookReference(title: "Pendulum", folder: "Physics/Labs")
        let other = try await library.create(TestSupport.notebook(3), as: pendulum)
        try await write(left, in: notebook)

        try await library.moveFolder("Physics", to: "Science")
        let mechanics = NotebookReference(title: "Mechanics", folder: "Science")
        #expect(try await library.unsentNotebooks() == [mechanics])
        #expect(try await library.openNotebook(mechanics).copy === notebook.copy)
        #expect(try await library.place(of: other)?.path == "Science/Labs/Pendulum.notetrove")
        #expect(try await library.exchange(notebook).problems.isEmpty)
        #expect(try await library.unsentNotebooks().isEmpty)
    }

    @Test func aFolderWithASimilarNameIsLeftAlone() async throws {
        let notebook = try await createMechanics()
        try await location.addFolder("Phys")
        try await library.moveFolder("Phys", to: "Chemistry")
        #expect(try await library.place(of: notebook) == mechanics)
        #expect(mechanics.isInside(""))
        #expect(mechanics.isInside("Physics"))
        #expect(!mechanics.isInside("Phys"))
    }

    @Test func aFolderCanBeMovedIntoAnother() async throws {
        let notebook = try await createMechanics()
        try await location.addFolder("Archive")
        try await library.moveFolder("Physics", to: "Archive/Physics")
        #expect(try await library.place(of: notebook)?.folder == "Archive/Physics")
        #expect(try await location.items(in: "") == [.folder(path: "Archive")])
    }

    @Test func aFolderDoesNotReplaceAnother() async throws {
        let notebook = try await createMechanics()
        try await location.addFolder("Chemistry")
        await #expect(throws: FileError.self) { try await library.moveFolder("Physics", to: "Chemistry") }
        #expect(try await library.place(of: notebook) == mechanics)
    }

    @Test func onlyTheCaseOfANameCanChange() async throws {
        let notebook = try await createMechanics()
        try await library.moveFolder("Physics", to: "physics")
        #expect(try await library.place(of: notebook)?.folder == "physics")
        #expect(try await location.items(in: "") == [.folder(path: "physics")])
    }

    @Test func aDeletedFolderIsComplete() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        await library.close(notebook)
        try await library.removeFolder("Physics")
        let deleted = test.location(at: test.trash).files(of: mechanics)
        #expect(try await deleted.strokeIDs.count == 1)
        #expect(try await library.copies.records().isEmpty)
        #expect(try await location.items(in: "").isEmpty)
    }

    /// The private copy can have the only readable version of a page.
    @Test func aRestoredFolderGoesOnWithThePrivateCopies() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        try await exchange(notebook, mechanics)
        await library.close(notebook)
        try test.put([], "Library/\(mechanics.path)/pages/\(PageID.numbered(1)).json.gz")
        try await library.removeFolder("Physics")

        try FileManager.default.moveItem(
            at: test.trash.appending(path: "Physics"),
            to: test.url.appending(path: "Library/Restored")
        )
        let restored = NotebookReference(title: "Mechanics", folder: "Restored")
        let again = try await library.openNotebook(restored)
        #expect(again.folder == notebook.folder)
        #expect(try await again.copy.ready(.numbered(1)).strokes.count == 1)
        #expect(try await library.place(of: again) == restored)
    }

    /// Nobody could get it back.
    @Test func aFullFolderIsNotDeletedWithoutATrash() async throws {
        await library.close(try await createMechanics())
        try await location.addFolder("Empty")
        let place = FolderLocation(test.url.appending(path: "Library")) { _ in throw CocoaError(.featureUnsupported) }
        let library = Library(place, privateCopies: test.url.appending(path: "Private"))
        await #expect(throws: FileError.notEmpty) { try await library.removeFolder("Physics") }
        #expect(await location.exists(mechanics))
        try await library.removeFolder("Empty")
        #expect(try await location.items(in: "") == [.folder(path: "Physics")])
    }

    @Test func nothingIsDeletedIfEditsCannotBeSent() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        try test.put([], "Library/\(mechanics.path)/notebook.json")
        await #expect(throws: StoreError.unreadablePageList(.empty)) { try await library.removeFolder("Physics") }
        #expect(await location.exists(mechanics))
        #expect(try await library.unsentNotebooks() == [mechanics])
    }

    @Test func editsOfANotebookThatSomeoneElseHasDeletedStay() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        try FileManager.default.removeItem(at: test.url.appending(path: "Library/" + mechanics.path))
        try await library.removeFolder("Physics")
        #expect(try await library.unsentNotebooks() == [mechanics])
    }

    /// It would get the edits that someone has thrown away with the original.
    @Test func aDuplicateDoesNotGetEditsOfTheDeletedOriginal() async throws {
        let notebook = try await createMechanics()
        let backup = NotebookReference(title: "Backup")
        try FileManager.default.copyItem(
            at: test.url.appending(path: "Library/\(mechanics.path)"),
            to: test.url.appending(path: "Library/\(backup.path)")
        )
        try await write(left, in: notebook)
        await library.close(notebook)
        try await library.removeFolder("Physics")
        let opened = try await library.openNotebook(backup)
        #expect(try await opened.copy.ready(.numbered(1)).strokes.isEmpty)
    }

    /// Nobody could delete the folder otherwise.
    @Test func anotherNotebookWithTheOldNameIsNotMistaken() async throws {
        let notebook = try await createMechanics()
        try await write(left, in: notebook)
        await library.close(notebook)
        try moveInFiles(mechanics.path, to: "Mechanics.notetrove")
        var other = TestSupport.notebook(3)
        other.pageList = PageList(id: NotebookID(), pages: other.pageList.pages)
        _ = try test.putNotebook(other, "Library/\(mechanics.path)")
        try await library.removeFolder("Physics")

        let opened = try await library.openNotebook(NotebookReference(title: "Mechanics"))
        #expect(opened.folder == notebook.folder)
        #expect(try await opened.copy.ready(.numbered(1)).strokes.count == 1)
    }

    @Test func thePrivateCopyOfADamagedNotebookIsRemovedAfterAMonth() async throws {
        await library.close(try await createMechanics())
        try test.put([], "Library/\(mechanics.path)/pages/\(PageID.numbered(1)).json.gz")
        try await library.removeFolder("Physics")
        try await library.cleanUp()
        #expect(try await library.copies.records().count == 1)
        try await library.cleanUp(now: Date(timeIntervalSinceNow: PrivateCopies.lifetime + 60))
        #expect(try await library.copies.records().isEmpty)
    }

    /// The iPad can be full.
    @Test func aFolderGoesBackIfAPrivateCopyCannotFollow() async throws {
        let notebook = try await createMechanics()
        try await location.addFolder("Physics/Labs")
        let pendulum = NotebookReference(title: "Pendulum", folder: "Physics/Labs")
        let other = try await library.create(TestSupport.notebook(3), as: pendulum)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: other.folder.path)
        defer { chmod(other.folder.path, 0o700) }
        await #expect(throws: (any Error).self) { try await library.moveFolder("Physics", to: "Science") }
        #expect(try await location.items(in: "") == [.folder(path: "Physics")])
        #expect(try await library.place(of: notebook) == mechanics)
        #expect(try await library.place(of: other) == pendulum)
    }
}
