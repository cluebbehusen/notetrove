import Foundation
import NotebookFormat
import NotebookStore
import Testing

@testable import NotebookUI

/// Each folder in a place is a library. An ordinary folder stands in for iCloud Drive.
@MainActor
@Suite final class LibrariesTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "LibrariesTests-\(UUID().uuidString)")
    private let store: UserDefaults
    private let storeName = "LibrariesTests-\(UUID().uuidString)"

    init() throws {
        store = try #require(UserDefaults(suiteName: storeName))
        try FileManager.default.createDirectory(at: folder.appending(path: "iPad"), withIntermediateDirectories: true)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: storeName)
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            print("could not remove \(folder.path): \(error)")
        }
    }

    /// Starts the app as it would be with these folders.
    private func start(with folders: String...) async throws -> AppModel {
        for path in folders { try addFolder(path) }
        let app = await AppModel.start(
            LibraryFolder(
                store,
                cloud: .local(folder.appending(path: "Cloud")),
                deviceFolder: folder.appending(path: "iPad"),
                privateCopies: folder.appending(path: "Private")
            )
        )
        await app.library.refresh()
        await app.findOtherLibraries()
        return app
    }

    private func addFolder(_ path: String) throws {
        try FileManager.default.createDirectory(at: folder.appending(path: path), withIntermediateDirectories: true)
    }

    private func isThere(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: path).path)
    }

    private func create(_ title: String, in folder: String, _ app: AppModel) async {
        await app.create(NewNotebook(title: title, folder: folder, paper: PaperChoice()))
        await app.close()
    }

    @Test func aLibraryOnlyShowsWhatIsInIt() async throws {
        let app = try await start(with: "Cloud/School/Physics", "Cloud/Art")
        let library = app.library
        #expect(library.libraries == ["Art", "School"])
        #expect(library.name == "Art")
        await create("Trees", in: "Art", app)
        await create("Pendulum", in: "School/Physics", app)
        #expect(library.name == "School")
        #expect(library.folders == ["School/Physics"])
        #expect(library.label(for: "School/Physics") == "Physics")
        #expect(library.entries(in: .recents).map(\.reference.title) == ["Pendulum"])
        #expect(library.entries(in: .all).map(\.reference.title) == ["Pendulum"])
        library.show("Art")
        #expect(library.entries(in: .all).map(\.reference.title) == ["Trees"])
        #expect(library.folders.isEmpty)
    }

    @Test func theFirstLibraryGetsItsFolderWithTheFirstNotebook() async throws {
        let app = try await start()
        #expect(app.library.name == "Notebooks")
        #expect(app.libraries(in: .cloud) == [app.shownLibrary])
        #expect(!app.library.isAdded)
        #expect(!isThere("Cloud/Notebooks"))
        await create("One", in: app.library.root, app)
        #expect(isThere("Cloud/Notebooks/One.notetrove"))
        #expect(app.library.isAdded)
    }

    /// iCloud Drive can need a while before it knows all folders.
    @Test func theLastLibraryIsShownWhenItArrives() async throws {
        let app = try await start(with: "Cloud/Art", "Cloud/School")
        await app.show(LibraryChoice(place: .cloud, name: "School"))
        try FileManager.default.removeItem(at: folder.appending(path: "Cloud/School"))

        let next = try await start()
        #expect(next.library.name == "Art")
        try addFolder("Cloud/School/Physics")
        await next.library.refresh()
        #expect(next.library.name == "School")
        next.library.section = .folder("School/Physics")
        next.library.show("Art")
        #expect(next.library.section == .recents)
    }

    /// It would be taken away from someone who has begun to work in the one that is shown instead.
    @Test func aLibraryInUseIsNotReplaced() async throws {
        let app = try await start(with: "Cloud/Art", "Cloud/School")
        app.library.show("School")
        try FileManager.default.removeItem(at: folder.appending(path: "Cloud/School"))
        await app.library.refresh()
        #expect(app.library.name == "Art")
        app.library.keep()
        try addFolder("Cloud/School")
        await app.library.refresh()
        #expect(app.library.name == "Art")
    }

    @Test func thereIsOneObjectForEachPlace() async throws {
        let app = try await start(with: "Cloud/School", "iPad/Diary")
        let cloud = app.library
        await app.show(LibraryChoice(place: .device, name: "Diary"))
        #expect(app.library !== cloud)
        await app.show(LibraryChoice(place: .cloud, name: "School"))
        #expect(app.library === cloud)
    }

    @Test func aLibraryCanBeInAnotherPlace() async throws {
        let app = try await start(with: "Cloud/School", "iPad/Diary")
        let diary = LibraryChoice(place: .device, name: "Diary")
        #expect(app.libraries(in: .device) == [diary])
        await app.show(diary)
        #expect(app.shownLibrary == diary)
        #expect(app.libraries(in: .cloud) == [LibraryChoice(place: .cloud, name: "School")])
        #expect(try await start().shownLibrary == diary)
    }

    @Test func aFolderFromElsewhereIsOneLibrary() async throws {
        let app = try await start(with: "Cloud/School", "Other/Physics")
        await app.openFolder(folder.appending(path: "Other"))
        #expect(app.shownLibrary.name == "Other")
        #expect(app.library.folders == ["Physics"])
        #expect(app.library.libraries.isEmpty)
        await create("One", in: app.library.root, app)
        #expect(isThere("Other/One.notetrove"))
        #expect(app.library.entries(in: .loose).isEmpty)

        let other = app.shownLibrary
        await app.show(LibraryChoice(place: .cloud, name: "School"))
        #expect(app.libraries(in: nil) == [other])
        await create("Two", in: "School", app)
        await app.move(NotebookReference(title: "Two", folder: "School"), to: other)
        #expect(isThere("Other/Two.notetrove"))
        await app.show(other)
        #expect(app.library.entries.count == 2)
        #expect(app.failure == nil)
    }

    @Test func newLibrariesCanBeInBothPlaces() async throws {
        let app = try await start(with: "Cloud/School")
        #expect(app.placesForLibraries == [.cloud, .device])
        await app.addLibrary("school", in: .cloud)
        #expect(app.shownLibrary == LibraryChoice(place: .cloud, name: "school 2"))
        await app.addLibrary("Diary", in: .device)
        #expect(app.shownLibrary == LibraryChoice(place: .device, name: "Diary"))
        #expect(isThere("iPad/Diary"))
        await app.addLibrary(" ", in: .cloud)
        #expect(app.shownLibrary == LibraryChoice(place: .device, name: "Diary"))
        #expect(app.failure == nil)
    }

    @Test func aRenamedLibraryStaysInSight() async throws {
        let app = try await start(with: "Cloud/Art", "Cloud/School/Physics")
        app.library.show("School")
        await create("Pendulum", in: "School/Physics", app)
        app.library.section = .folder("School/Physics")
        await app.renameFolder("School", to: "University")
        #expect(app.library.name == "University")
        #expect(app.library.section == .folder("University/Physics"))
        #expect(app.library.entries.map(\.reference.title) == ["Pendulum"])
        #expect(try await start().library.name == "University")
    }

    @Test func notebooksCanMoveToOtherLibraries() async throws {
        let app = try await start(with: "Cloud/Art", "Cloud/School", "iPad/Diary")
        await create("One", in: "Art", app)
        await app.move(NotebookReference(title: "One", folder: "Art"), to: LibraryChoice(place: .cloud, name: "School"))
        #expect(isThere("Cloud/School/One.notetrove"))
        #expect(app.library.name == "Art")
        #expect(app.library.entries.isEmpty)
        await app.move(
            NotebookReference(title: "One", folder: "School"),
            to: LibraryChoice(place: .device, name: "Diary")
        )
        #expect(isThere("iPad/Diary/One.notetrove"))
        #expect(!isThere("Cloud/School/One.notetrove"))
        #expect(app.failure == nil)
    }

    /// The menu can still list a library that another device has renamed.
    @Test func aLibraryThatIsGoneDoesNotLookEmpty() async throws {
        let app = try await start(with: "Cloud/School", "iPad/Diary")
        await app.show(LibraryChoice(place: .device, name: "Diary"))
        try FileManager.default.moveItem(
            at: folder.appending(path: "Cloud/School"),
            to: folder.appending(path: "Cloud/University")
        )
        await app.show(LibraryChoice(place: .cloud, name: "School"))
        #expect(app.failure != nil)
        #expect(app.shownLibrary == LibraryChoice(place: .cloud, name: "University"))
    }

    @Test func aDamagedRecordDoesNotHideNotebooks() async throws {
        try addFolder("Private/iCloud Drive/Damaged")
        try Data([1]).write(to: folder.appending(path: "Private/iCloud Drive/Damaged/record.json"))
        let app = try await start(with: "Cloud/School/One.notetrove")
        #expect(app.library.entries.map(\.reference.title) == ["One"])
        #expect(app.library.isLoaded)
        #expect(app.library.failure != nil)
    }

    /// Another device has renamed it in the meantime.
    @Test func aNotebookDoesNotBringBackALibraryThatIsGone() async throws {
        let app = try await start(with: "Cloud/School", "Cloud/Art", "iPad/Diary")
        await create("One", in: "School", app)
        let one = NotebookReference(title: "One", folder: "School")
        for (path, place) in [("Cloud/Art", LibraryFolder.Kind.cloud), ("iPad/Diary", .device)] {
            app.failure = nil
            try FileManager.default.removeItem(at: folder.appending(path: path))
            await app.move(one, to: LibraryChoice(place: place, name: String(path.split(separator: "/")[1])))
            #expect(app.failure != nil)
            #expect(!isThere(path))
            #expect(isThere("Cloud/School/One.notetrove"))
        }
    }

    @Test func notebooksOutsideOfALibraryCanBeReached() async throws {
        let app = try await start(with: "Cloud/School", "iPad/Loose.notetrove")
        let choice = LibraryChoice(place: .device, name: "Notebooks")
        #expect(app.libraries(in: .device) == [choice])
        await app.show(choice)
        #expect(app.library.section == .loose)
        #expect(app.library.entries(in: .loose).map(\.reference.title) == ["Loose"])
        #expect(!isThere("iPad/Notebooks"))
    }

    @Test func notebooksBesideTheLibrariesCanBeMovedIntoOne() async throws {
        let app = try await start()
        await create("One", in: "", app)
        let library = app.library
        #expect(library.entries.isEmpty)
        #expect(library.entries(in: .loose).map(\.reference.title) == ["One"])
        library.section = .loose
        try await library.move(NotebookReference(title: "One"), to: library.root)
        #expect(library.section == .recents)
        #expect(library.entries.map(\.reference.path) == ["Notebooks/One.notetrove"])
    }
}
