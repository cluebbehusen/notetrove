import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookStore

private let first = PageID.numbered(1)
private let left = stroke(10, x: 100, y: 100)
private let right = stroke(11, x: 300, y: 100)

/// Moving notebooks from one library to another.
@Suite struct MovingTests: LibraryTesting {
    let test: TestFolder
    let location: FolderLocation
    let library: Library
    private let cloud: FolderLocation

    init() throws {
        (test, location, library) = try Self.setUp()
        let root = test.url.appending(path: "Cloud")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        cloud = test.location(at: root)
    }

    private var privateCloud: URL { test.url.appending(path: "Private Cloud") }

    private func target(failing operation: FailingLocation.Operation? = nil) -> Library {
        Library(
            operation.map { FailingLocation(location: cloud, failing: $0) } ?? cloud,
            privateCopies: privateCloud
        )
    }

    private func source(failing operation: FailingLocation.Operation) -> Library {
        Library(
            FailingLocation(location: location, failing: operation),
            privateCopies: test.url.appending(path: "Private")
        )
    }

    private func notebooks(in location: FolderLocation) async throws -> [NotebookReference] {
        try await location.items(in: "Physics").compactMap { item in
            if case .notebook(let reference, _) = item { reference } else { nil }
        }
    }

    @Test func takesEverythingAlong() async throws {
        let opened = try await createMechanics()
        try await write(left, in: opened)
        try await exchange(opened, mechanics)
        // This one is only in the private copy.
        try await write(right, in: opened)
        await library.close(opened)
        try test.put([1], "Library/\(mechanics.path)/notes from another program.txt")
        let history = opened.folder.appending(path: "history")
        #expect(FileManager.default.fileExists(atPath: history.path))

        let other = target()
        #expect(try await library.move(mechanics, to: other) == mechanics)
        #expect(try await notebooks(in: location).isEmpty)
        #expect(try await cloud.files(of: mechanics).strokeIDs.count == 2)
        #expect(try test.bytes("Cloud/\(mechanics.path)/notes from another program.txt") == [1])

        let moved = try await other.openNotebook(mechanics)
        #expect(moved.device == opened.device)
        #expect(try await moved.copy.ready(first).strokes.count == 2)
        #expect(FileManager.default.fileExists(atPath: moved.folder.appending(path: "history").path))
        #expect(try PrivateCopies(url: test.url.appending(path: "Private")).records().isEmpty)
    }

    /// The original stays until everything has arrived, and a second attempt doesn't make a second notebook.
    @Test(arguments: FailingLocation.Operation.allCases)
    func aFailedMoveLosesNothingAndCanBeRepeated(operation: FailingLocation.Operation) async throws {
        let opened = try await createMechanics()
        try await write(left, in: opened)
        await library.close(opened)
        await #expect(throws: (any Error).self) {
            switch operation {
            case .copy, .remove: try await source(failing: operation).move(mechanics, to: target())
            case .add, .exchange: try await library.move(mechanics, to: target(failing: operation))
            }
        }
        #expect(try await notebooks(in: location) == [mechanics])

        // Someone can go on writing in the original.
        let again = Library(location, privateCopies: test.url.appending(path: "Private"))
        let notebook = try await again.openNotebook(mechanics)
        #expect(try await notebook.copy.ready(first).strokes.count == 1)
        try await write(right, in: notebook)
        await again.close(notebook)

        let other = target()
        try await again.move(mechanics, to: other)
        #expect(try await notebooks(in: location).isEmpty)
        #expect(try await notebooks(in: cloud) == [mechanics])
        #expect(try await cloud.files(of: mechanics).strokeIDs.count == 2)
        #expect(try await other.unsentNotebooks().isEmpty)
        #expect(try PrivateCopies(url: privateCloud).records().count == 1)
        #expect(try PrivateCopies(url: test.url.appending(path: "Private")).records().isEmpty)
    }

    @Test func canGoToAnotherFolder() async throws {
        let opened = try await createMechanics()
        try await write(left, in: opened)
        await library.close(opened)
        let other = target()
        let moved = try await library.move(mechanics, to: other, in: "School/Year 1")
        #expect(moved == NotebookReference(title: "Mechanics", folder: "School/Year 1"))
        #expect(try await cloud.files(of: moved).strokeIDs.count == 1)
        #expect(try await notebooks(in: location).isEmpty)
        let top = try await other.move(moved, to: library, in: "")
        #expect(top == NotebookReference(title: "Mechanics"))
        #expect(try await location.files(of: top).strokeIDs.count == 1)
    }

    @Test func anotherNotebookWithTheSameNameIsNotTouched() async throws {
        await library.close(try await createMechanics())
        try await cloud.addFolder("Physics")
        var other = notebook(5)
        other.pageList = PageList(id: NotebookID(), pages: other.pageList.pages)
        let there = try test.putNotebook(other, "Cloud/\(mechanics.path)")
        let moved = try await library.move(mechanics, to: target())
        #expect(moved == NotebookReference(title: "Mechanics 2", folder: "Physics"))
        #expect(try there.notebook() == other)
        #expect(try await notebooks(in: cloud).count == 2)
    }

    /// The notebook that was in the way is gone by the time of the second attempt.
    @Test func aSecondAttemptFindsTheNotebookUnderItsNewName() async throws {
        await library.close(try await createMechanics())
        try await cloud.addFolder("Physics")
        var other = notebook(5)
        other.pageList = PageList(id: NotebookID(), pages: other.pageList.pages)
        _ = try test.putNotebook(other, "Cloud/\(mechanics.path)")
        await #expect(throws: (any Error).self) { try await source(failing: .remove).move(mechanics, to: target()) }
        try await cloud.remove(mechanics)

        let second = NotebookReference(title: "Mechanics 2", folder: "Physics")
        #expect(try await library.move(mechanics, to: target()) == second)
        #expect(try await notebooks(in: cloud) == [second])
        #expect(try PrivateCopies(url: privateCloud).records().map(\.record.place) == [second])
    }

    /// Both libraries are in the same folder. The only notebook must not end up in the trash.
    @Test func aNotebookIsNeverMovedOntoItself() async throws {
        await library.close(try await createMechanics())
        await #expect(throws: (any Error).self) { try await library.move(mechanics, to: otherLibrary) }
        #expect(try await notebooks(in: location) == [mechanics])
    }

    /// Someone went on writing in the original after the first attempt.
    @Test func aSecondAttemptTakesTheHistoryAlong() async throws {
        let opened = try await createMechanics()
        try await write(left, in: opened)
        await library.close(opened)
        await #expect(throws: (any Error).self) { try await source(failing: .remove).move(mechanics, to: target()) }
        let again = Library(location, privateCopies: test.url.appending(path: "Private"))
        let notebook = try await again.openNotebook(mechanics)
        try await write(right, in: notebook)
        await again.close(notebook)
        let other = target()
        try await again.move(mechanics, to: other)

        let moved = try await other.openNotebook(mechanics)
        let versions = try await moved.copy.earlierVersions(of: first).map { try $0.load().strokes.count }
        #expect(versions == [1, 0])
    }

    /// Another program has added or changed a file since the first attempt. An exchange doesn't know these files.
    @Test(arguments: ["notes.txt", "attachments/new.txt"])
    func aSecondAttemptNoticesFilesFromOtherPrograms(name: String) async throws {
        await library.close(try await createMechanics())
        try test.put([1], "Library/\(mechanics.path)/notes.txt")
        await #expect(throws: (any Error).self) { try await source(failing: .remove).move(mechanics, to: target()) }
        try test.put([1, 2], "Library/\(mechanics.path)/\(name)")
        await #expect(throws: StoreError.changesNotSent) { try await library.move(mechanics, to: target()) }
        #expect(try test.bytes("Library/\(mechanics.path)/\(name)") == [1, 2])

        try test.put([1, 2], "Cloud/\(mechanics.path)/\(name)")
        try await library.move(mechanics, to: target())
        #expect(try await notebooks(in: location).isEmpty)
    }

    /// The change comes after the notebook was copied and before the original is removed.
    @Test(arguments: ["notes.txt", "attachments/notes.txt"])
    func aFileFromAnotherProgramCanChangeInTheMeantime(name: String) async throws {
        await library.close(try await createMechanics())
        let path = "Library/\(mechanics.path)/\(name)"
        try test.put([1], path)
        let test = test
        let busy = FailingLocation(location: cloud, afterAdding: { try test.put([1, 2], path) })
        await #expect(throws: (any Error).self) {
            try await library.move(mechanics, to: Library(busy, privateCopies: privateCloud))
        }
        #expect(try test.bytes(path) == [1, 2])
    }

    @Test func anUnreadablePageInTheCloudKeepsTheOriginal() async throws {
        await library.close(try await createMechanics())
        await #expect(throws: (any Error).self) { try await source(failing: .remove).move(mechanics, to: target()) }
        let again = Library(location, privateCopies: test.url.appending(path: "Private"))
        let notebook = try await again.openNotebook(mechanics)
        try await write(left, in: notebook)
        await again.close(notebook)
        try test.put([], "Cloud/\(mechanics.path)/pages/\(first).json.gz")
        await #expect(throws: StoreError.changesNotSent) { try await again.move(mechanics, to: target()) }
        #expect(try await location.files(of: mechanics).strokeIDs.count == 1)
    }

    /// The page is damaged in both places, and only the private copy still has what was written on it.
    @Test func theLastReadableVersionOfAPageIsKept() async throws {
        await library.close(try await createMechanics())
        await #expect(throws: (any Error).self) { try await source(failing: .remove).move(mechanics, to: target()) }
        let again = Library(location, privateCopies: test.url.appending(path: "Private"))
        let notebook = try await again.openNotebook(mechanics)
        try await write(left, in: notebook)
        try await exchange(notebook, mechanics)
        await again.close(notebook)
        for place in ["Library", "Cloud"] {
            try test.put([], "\(place)/\(mechanics.path)/pages/\(first).json.gz")
        }
        await #expect(throws: StoreError.changesNotSent) { try await again.move(mechanics, to: target()) }
        #expect(try await notebooks(in: location) == [mechanics])
        #expect(try await PrivateCopy(at: notebook.folder).ready(first).strokes.count == 1)
    }

    /// It can't be read, and it still belongs to the notebook.
    @Test func aDamagedPageMovesAlong() async throws {
        await library.close(try await createMechanics())
        let page = "\(mechanics.path)/pages/\(PageID.numbered(2)).json.gz"
        try test.put([1, 2, 3], "Library/\(page)")
        try await library.move(mechanics, to: target())
        #expect(try test.bytes("Cloud/\(page)") == [1, 2, 3])
        #expect(try await notebooks(in: location).isEmpty)
    }

    /// Another program has replaced it since the first attempt, for example with a newer format.
    @Test func aDamagedPageThatHasChangedKeepsTheOriginal() async throws {
        await library.close(try await createMechanics())
        let page = "\(mechanics.path)/pages/\(PageID.numbered(2)).json.gz"
        try test.put([1, 2, 3], "Library/\(page)")
        await #expect(throws: (any Error).self) { try await source(failing: .remove).move(mechanics, to: target()) }
        try test.put([4, 5, 6], "Library/\(page)")
        let again = Library(location, privateCopies: test.url.appending(path: "Private"))
        await #expect(throws: StoreError.changesNotSent) {
            try await again.move(mechanics, to: Library(cloud, privateCopies: test.url.appending(path: "Other")))
        }
        #expect(try test.bytes("Library/\(page)") == [4, 5, 6])
    }

    /// The first attempt has put the notebook into the cloud, and another device has deleted a page there since.
    @Test func aPageThatWasDeletedInBetweenStaysDeleted() async throws {
        await library.close(try await createMechanics())
        await #expect(throws: (any Error).self) { try await source(failing: .remove).move(mechanics, to: target()) }
        let device = Library(cloud, privateCopies: test.url.appending(path: "Other Device"))
        let theirs = try await device.openNotebook(mechanics)
        let id = theirs.device
        try await theirs.copy.edit { $0.deletePage(.numbered(2), by: id, at: "2026-12-26T12:00:00Z") }
        _ = try await device.exchange(theirs)

        try await library.move(mechanics, to: target())
        #expect(try await notebooks(in: location).isEmpty)
        #expect(
            try PackageFolder(test.url.appending(path: "Cloud/\(mechanics.path)")).notebook().pageList.pages == [first]
        )
    }

    @Test func notebooksThatAreOnlyInTheCloudAreListed() async throws {
        try test.put([], "Cloud/.Waves.notetrove.icloud")
        try test.put([], "Cloud/.hidden")
        let waves = NotebookReference(title: "Waves")
        #expect(try await cloud.items(in: "") == [.notebook(waves, modified: .distantPast)])
        #expect(await cloud.exists(waves))
        let deleted = test.url.appending(path: "Cloud/Physics/Light.notetrove/pages/1.json")
        #expect(cloud.notebook(containing: deleted) == NotebookReference(title: "Light", folder: "Physics"))
    }
}
