import Foundation
import NotebookEditing
import NotebookFormat
import NotebookStore
import Synchronization
import Testing

@testable import NotebookUI

/// Where the library is with and without iCloud Drive, and how notebooks get there. An ordinary folder stands in for it.
@MainActor
@Suite final class CloudTests {
    /// Who is signed in.
    private nonisolated final class Account: Sendable {
        private let state = Mutex<Data?>(Data([1]))
        var token: Data? {
            get { state.withLock { $0 } }
            set { state.withLock { $0 = newValue } }
        }
        var isOn: Bool {
            get { token != nil }
            set { token = newValue ? Data([1]) : nil }
        }
    }

    private let folder = FileManager.default.temporaryDirectory.appending(path: "CloudTests-\(UUID().uuidString)")
    private let store: UserDefaults
    private let storeName = "CloudTests-\(UUID().uuidString)"
    private let cloud = Account()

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

    /// A new object each time, as after a new start of the app.
    private var library: LibraryFolder {
        let cloud = cloud
        return LibraryFolder(
            store,
            cloud: .local(folder.appending(path: "Cloud")) { cloud.token },
            deviceFolder: folder.appending(path: "iPad"),
            privateCopies: folder.appending(path: "Private")
        )
    }

    /// Creates notebooks while iCloud Drive is off, so that they are on the iPad.
    private func createOnDevice(_ titles: String...) async {
        cloud.isOn = false
        let app = await AppModel.start(library)
        for title in titles {
            await app.create(NewNotebook(title: title, folder: "Notebooks", paper: PaperChoice()))
            await app.close()
        }
        await app.pause()
        cloud.isOn = true
    }

    private let one = NotebookReference(title: "One", folder: "Notebooks")

    /// As when the library is on the screen.
    private func start() async -> AppModel {
        let app = await AppModel.start(library)
        await app.library.refresh()
        return app
    }

    private func names(in place: String) throws -> [String] {
        let url = folder.appending(path: place)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: url.path).filter { $0.hasSuffix(".notetrove") }
            .sorted()
    }

    // MARK: Which library

    @Test func aNewIPadUsesTheCloudAndRemembersIt() async {
        #expect(await library.current().kind == .cloud)
        cloud.isOn = false
        let folder = library
        #expect(await folder.current().kind == .device)
        #expect(folder.failure != nil)
        cloud.isOn = true
        #expect(await library.current().kind == .cloud)
    }

    @Test func withoutTheCloudTheIPadIsUsedUntilThereIsOne() async {
        cloud.isOn = false
        let folder = library
        let place = await folder.current()
        #expect(place.kind == .device)
        #expect(folder.failure == nil)
        #expect(await !folder.isOutdated(place))
        cloud.isOn = true
        #expect(await folder.isOutdated(place))
        #expect(await folder.current().kind == .cloud)
    }

    /// There may be notebooks in it, and they would be out of sight.
    @Test func aFolderThatCannotBeReadIsNotEmpty() async throws {
        let physics = folder.appending(path: "iPad/Physics")
        try FileManager.default.createDirectory(at: physics, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: physics.path)
        defer { chmod(physics.path, 0o700) }
        #expect(await library.notebooksOnDevice() == nil)
        #expect(await library.current().kind == .device)
    }

    /// The trash is a hidden folder next to them.
    @Test func deletedNotebooksDoNotCount() async throws {
        try FileManager.default.createDirectory(
            at: folder.appending(path: "iPad/.Trash/One.notetrove"),
            withIntermediateDirectories: true
        )
        #expect(await library.notebooksOnDevice() == 0)
        #expect(await library.current().kind == .cloud)
    }

    /// They would seem to be gone otherwise.
    @Test func notebooksOnTheIPadStayInSight() async {
        await createOnDevice("One")
        let app = await AppModel.start(library)
        #expect(app.library.place.kind == .device)
        let next = await AppModel.start(library)
        #expect(next.library.place.kind == .device)
    }

    @Test func theAppFollowsWhenTheCloudIsTurnedOffAndOn() async {
        let app = await AppModel.start(library)
        #expect(app.library.place.kind == .cloud)
        cloud.isOn = false
        await app.resume()
        #expect(app.library.place.kind == .device)
        #expect(app.failure != nil)
        cloud.isOn = true
        await app.resume()
        #expect(app.library.place.kind == .cloud)
    }

    @Test func withoutTheCloudNothingCanBeMovedThere() async {
        await createOnDevice("One")
        cloud.isOn = false
        let app = await start()
        #expect(!app.canMoveToCloud)
        await app.moveLibraryToCloud()
        #expect(app.library.place.kind == .device)
        await app.show(LibraryChoice(place: .cloud, name: "Notebooks"))
        #expect(app.library.place.kind == .device)
        #expect(app.failure != nil)
        #expect(library.movingToCloud == nil)
    }

    /// The iPad was only shown because iCloud Drive was turned off, until someone has decided for it.
    @Test func aLibraryThatSomeoneHasPickedStays() async throws {
        await createOnDevice("One")
        let app = await start()
        await app.moveLibraryToCloud()
        cloud.isOn = false
        await app.resume()
        #expect(app.library.place.kind == .device)
        await app.show(LibraryChoice(place: .device, name: "Notebooks"))
        cloud.isOn = true
        await app.resume()
        #expect(app.library.place.kind == .device)
    }

    // MARK: Moving

    @Test func movesAllNotebooks() async throws {
        await createOnDevice("One", "Two")
        let app = await start()
        await app.moveLibraryToCloud()
        #expect(app.failure == nil)
        #expect(app.move == nil)
        #expect(app.library.place.kind == .cloud)
        #expect(app.library.entries.count == 2)
        #expect(try names(in: "Cloud/Notebooks") == ["One.notetrove", "Two.notetrove"])
        #expect(try names(in: "iPad/Notebooks").isEmpty)
        #expect(await library.notebooksOnDevice() == 0)
        await app.open(one)
        #expect(app.session != nil)
    }

    /// The library is empty at first, and then only these notebooks could be seen.
    @Test func aMovedLibraryIsShownBesideOldNotebooks() async throws {
        await createOnDevice("One", "Two")
        let cloud = folder.appending(path: "Cloud")
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: folder.appending(path: "iPad/Notebooks/Two.notetrove"),
            to: cloud.appending(path: "Old.notetrove")
        )
        let app = await start()
        let moving = Task { await app.moveLibraryToCloud() }
        while app.library.place.kind != .cloud { await Task.yield() }
        await app.library.refresh()
        await moving.value
        #expect(app.library.section == .recents && app.library.entries.count == 2)
    }

    /// An empty folder is part of how someone has organized the library.
    @Test(arguments: ["paper.pdf", ".hidden"]) func movesFoldersAndLeavesOtherFiles(_ name: String) async throws {
        await createOnDevice("One")
        let notes = folder.appending(path: "iPad/Notebooks")
        try FileManager.default.createDirectory(
            at: notes.appending(path: "Physics/Labs"),
            withIntermediateDirectories: true
        )
        try Data([1]).write(to: notes.appending(path: name))
        let app = await start()
        await app.moveLibraryToCloud()
        #expect(app.failure?.message == "It contains other files.")
        #expect(app.library.folders == ["Notebooks/Physics", "Notebooks/Physics/Labs"])
        #expect(try names(in: "Cloud/Notebooks") == ["One.notetrove"])
        #expect(FileManager.default.fileExists(atPath: notes.appending(path: name).path))
    }

    @Test func otherLibrariesStayOnTheIPad() async throws {
        await createOnDevice("One")
        try FileManager.default.createDirectory(
            at: folder.appending(path: "iPad/Private"),
            withIntermediateDirectories: true
        )
        let app = await start()
        await app.moveLibraryToCloud()
        #expect(app.shownLibrary == LibraryChoice(place: .cloud, name: "Notebooks"))
        #expect(app.libraries(in: .device) == [LibraryChoice(place: .device, name: "Private")])
        #expect(app.libraries(in: .cloud) == [app.shownLibrary])
    }

    @Test func aNotebookThatCannotBeMovedIsNamedAndStays() async throws {
        await createOnDevice("Good", "Damaged")
        try Data().write(to: folder.appending(path: "iPad/Notebooks/Damaged.notetrove/notebook.json"))
        try FileManager.default.removeItem(at: folder.appending(path: "Private"))
        let app = await start()
        await app.moveLibraryToCloud()
        #expect(try #require(app.failure).message.contains("Damaged"))
        #expect(try names(in: "Cloud/Notebooks") == ["Good.notetrove"])
        #expect(try names(in: "iPad/Notebooks") == ["Damaged.notetrove"])
    }

    /// The notebook would be moved away under the hands of someone who writes in it.
    @Test func nothingOpensWhileNotebooksAreMoved() async throws {
        await createOnDevice("One", "Two")
        let app = await start()
        async let moving: Void = app.moveLibraryToCloud()
        while !app.isBusy, app.library.place.kind == .device { await Task.yield() }
        await app.open(one)
        #expect(app.session == nil)
        await moving
        #expect(try names(in: "Cloud/Notebooks").count == 2)
        await app.open(one)
        #expect(app.session != nil)
        await app.moveLibraryToCloud()
        #expect(app.library.entries.count == 2)
    }

    /// The app was ended after someone had agreed, and before everything was moved.
    @Test func goesOnAfterAnInterruption() async throws {
        await createOnDevice("One", "Two")
        let interrupted = library
        interrupted.use(try #require(await interrupted.place(.cloud)))
        interrupted.movingToCloud = "Notebooks"

        let app = await AppModel.start(library)
        #expect(app.library.place.kind == .cloud)
        await app.finishMoving()
        #expect(try names(in: "Cloud/Notebooks").count == 2)
        #expect(try names(in: "iPad/Notebooks").isEmpty)
        #expect(library.movingToCloud == nil)
        await app.finishMoving()
        #expect(app.move == nil)
    }

    /// iCloud Drive was turned off when the app was started again.
    @Test func goesOnWhenTheCloudIsBack() async throws {
        await createOnDevice("One")
        let interrupted = library
        interrupted.use(try #require(await interrupted.place(.cloud)))
        interrupted.movingToCloud = "Notebooks"
        cloud.isOn = false
        let app = await AppModel.start(library)
        #expect(app.library.place.kind == .device)
        cloud.isOn = true
        await app.resume()
        #expect(app.library.place.kind == .cloud)
        #expect(try names(in: "Cloud/Notebooks") == ["One.notetrove"])
    }

    @Test func goesOnWhenSomeoneChangesToTheCloud() async throws {
        await createOnDevice("One")
        let interrupted = library
        interrupted.movingToCloud = "Notebooks"
        interrupted.use(interrupted.devicePlace)
        try FileManager.default.createDirectory(
            at: folder.appending(path: "Cloud/School"),
            withIntermediateDirectories: true
        )
        let app = await start()
        #expect(app.library.place.kind == .device)
        await app.show(LibraryChoice(place: .cloud, name: "School"))
        #expect(try names(in: "Cloud/Notebooks") == ["One.notetrove"])
        #expect(library.movingToCloud == nil)
    }

    /// The last exchange of the closed notebook and moving would work on the same private copy.
    @Test func movingWaitsForTheNotebookThatIsClosing() async throws {
        await createOnDevice("One")
        let interrupted = library
        interrupted.use(try #require(await interrupted.place(.cloud)))
        interrupted.movingToCloud = "Notebooks"
        cloud.isOn = false
        let app = await AppModel.start(library)
        app.failure = nil
        await app.open(one)
        cloud.isOn = true
        var order: [String] = []
        withObservationTracking {
            _ = app.closing
        } onChange: {
            MainActor.assumeIsolated { order.append("close") }
        }
        withObservationTracking {
            _ = app.move
        } onChange: {
            MainActor.assumeIsolated { order.append("move") }
        }
        await app.close()
        #expect(order == ["close", "move"])
        #expect(app.library.place.kind == .cloud)
        #expect(try names(in: "Cloud/Notebooks") == ["One.notetrove"])
        #expect(try names(in: "iPad/Notebooks").isEmpty)
        #expect(app.failure == nil)
    }

    /// Someone signs out, or in with another account, while notebooks are moved.
    @Test(arguments: [nil, Data([2])]) func movingStopsWhenTheAccountChanges(_ token: Data?) async throws {
        await createOnDevice("One", "Two")
        let app = await start()
        let cloud = cloud
        withObservationTracking {
            _ = app.move
        } onChange: {
            cloud.token = token
        }
        await app.moveLibraryToCloud()
        #expect(try names(in: "iPad/Notebooks").count == 2)
        #expect(app.library.place.kind == (token == nil ? .device : .cloud))
        #expect(app.move == nil)
        #expect(app.failure != nil)

        cloud.isOn = true
        await app.resume()
        #expect(try names(in: "Cloud/Notebooks").count == 2)
        #expect(app.library.place.kind == .cloud)
    }

    /// They would end up in the iCloud Drive of someone else.
    @Test func doesNotGoOnWithAnotherAccount() async throws {
        await createOnDevice("One")
        let interrupted = library
        interrupted.use(try #require(await interrupted.place(.cloud)))
        interrupted.movingToCloud = "Notebooks"
        cloud.token = Data([2])
        let app = await AppModel.start(library)
        await app.finishMoving()
        #expect(try names(in: "iPad/Notebooks") == ["One.notetrove"])
        #expect(try names(in: "Cloud/Notebooks").isEmpty)
    }

    /// The app must not wait forever for an answer.
    @Test func aSearchThatTakesTooLongIsGivenUp() async {
        let slow = CloudFolder(account: { Data() }) {
            do {
                try await Task.sleep(for: .seconds(3600))
            } catch {
                return nil
            }
            return URL.temporaryDirectory
        }
        #expect(await slow.find(within: .milliseconds(50)) == nil)
    }
}
