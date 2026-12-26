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
            await app.create(NewNotebook(title: title, folder: "", pattern: .ruled, size: .letter))
            await app.close()
        }
        await app.pause()
        cloud.isOn = true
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
        #expect(app.isOfferingCloud)
        app.keepOnDevice()
        let next = await AppModel.start(library)
        #expect(next.library.place.kind == .device)
        #expect(!next.isOfferingCloud)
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

    @Test func aFailedAttemptToUseTheCloudChangesNothing() async {
        await createOnDevice("One")
        cloud.isOn = false
        let app = await AppModel.start(library)
        await app.useCloud(movingNotebooks: true)
        #expect(app.library.place.kind == .device)
        #expect(app.failure != nil)
        #expect(!library.isMovingToCloud)
    }

    // MARK: Moving

    @Test func movesAllNotebooks() async throws {
        await createOnDevice("One", "Two")
        let app = await AppModel.start(library)
        await app.useCloud(movingNotebooks: true)
        #expect(app.failure == nil)
        #expect(app.move == nil)
        #expect(app.library.place.kind == .cloud)
        #expect(app.library.entries.count == 2)
        #expect(try names(in: "Cloud") == ["One.notetrove", "Two.notetrove"])
        #expect(try names(in: "iPad").isEmpty)
        #expect(await library.notebooksOnDevice() == 0)
        await app.open(NotebookReference(title: "One"))
        #expect(app.session != nil)
    }

    @Test func notebooksThatAreLeftStayOnTheIPad() async throws {
        await createOnDevice("One")
        let app = await AppModel.start(library)
        await app.useCloud(movingNotebooks: false)
        #expect(app.library.place.kind == .cloud)
        #expect(try names(in: "iPad") == ["One.notetrove"])
        #expect(await library.notebooksOnDevice() == 1)
        await app.useCloud(movingNotebooks: true)
        #expect(try names(in: "Cloud") == ["One.notetrove"])
    }

    @Test func aNotebookThatCannotBeMovedIsNamedAndStays() async throws {
        await createOnDevice("Good", "Damaged")
        try Data().write(to: folder.appending(path: "iPad/Damaged.notetrove/notebook.json"))
        try FileManager.default.removeItem(at: folder.appending(path: "Private"))
        let app = await AppModel.start(library)
        await app.useCloud(movingNotebooks: true)
        #expect(try #require(app.failure).message.contains("Damaged"))
        #expect(try names(in: "Cloud") == ["Good.notetrove"])
        #expect(try names(in: "iPad") == ["Damaged.notetrove"])
    }

    /// The notebook would be moved away under the hands of someone who writes in it.
    @Test func nothingOpensWhileNotebooksAreMoved() async throws {
        await createOnDevice("One", "Two")
        let app = await AppModel.start(library)
        async let moving: Void = app.useCloud(movingNotebooks: true)
        await Task.yield()
        await app.open(NotebookReference(title: "One"))
        #expect(app.session == nil)
        await moving
        #expect(try names(in: "Cloud").count == 2)
        await app.open(NotebookReference(title: "One"))
        #expect(app.session != nil)
        await app.useCloud(movingNotebooks: true)
        #expect(app.library.entries.count == 2)
    }

    /// The app was ended after someone had agreed, and before everything was moved.
    @Test func goesOnAfterAnInterruption() async throws {
        await createOnDevice("One", "Two")
        let interrupted = library
        _ = await interrupted.useCloud()
        interrupted.isMovingToCloud = true

        let app = await AppModel.start(library)
        #expect(app.library.place.kind == .cloud)
        await app.finishMoving()
        #expect(try names(in: "Cloud").count == 2)
        #expect(try names(in: "iPad").isEmpty)
        #expect(!library.isMovingToCloud)
        await app.finishMoving()
        #expect(app.move == nil)
    }

    /// iCloud Drive was turned off when the app was started again.
    @Test func goesOnWhenTheCloudIsBack() async throws {
        await createOnDevice("One")
        let interrupted = library
        _ = await interrupted.useCloud()
        interrupted.isMovingToCloud = true
        cloud.isOn = false
        let app = await AppModel.start(library)
        #expect(app.library.place.kind == .device)
        cloud.isOn = true
        await app.resume()
        #expect(app.library.place.kind == .cloud)
        #expect(try names(in: "Cloud") == ["One.notetrove"])
    }

    /// The last exchange of the closed notebook and moving would work on the same private copy.
    @Test func movingWaitsForTheNotebookThatIsClosing() async throws {
        await createOnDevice("One")
        let interrupted = library
        _ = await interrupted.useCloud()
        interrupted.isMovingToCloud = true
        cloud.isOn = false
        let app = await AppModel.start(library)
        app.failure = nil
        await app.open(NotebookReference(title: "One"))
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
        #expect(try names(in: "Cloud") == ["One.notetrove"])
        #expect(try names(in: "iPad").isEmpty)
        #expect(app.failure == nil)
    }

    /// Someone signs out, or in with another account, while notebooks are moved.
    @Test(arguments: [nil, Data([2])]) func movingStopsWhenTheAccountChanges(_ token: Data?) async throws {
        await createOnDevice("One", "Two")
        let app = await AppModel.start(library)
        let cloud = cloud
        withObservationTracking {
            _ = app.move
        } onChange: {
            cloud.token = token
        }
        await app.useCloud(movingNotebooks: true)
        #expect(try names(in: "iPad").count == 2)
        #expect(app.library.place.kind == (token == nil ? .device : .cloud))
        #expect(app.move == nil)
        #expect(app.failure != nil)

        cloud.isOn = true
        await app.resume()
        #expect(try names(in: "Cloud").count == 2)
        #expect(app.library.place.kind == .cloud)
    }

    /// They would end up in the iCloud Drive of someone else.
    @Test func doesNotGoOnWithAnotherAccount() async throws {
        await createOnDevice("One")
        let interrupted = library
        _ = await interrupted.useCloud()
        interrupted.isMovingToCloud = true
        cloud.token = Data([2])
        let app = await AppModel.start(library)
        await app.finishMoving()
        #expect(try names(in: "iPad") == ["One.notetrove"])
        #expect(try names(in: "Cloud").isEmpty)
    }

    /// The app must not wait forever for an answer.
    @Test func aSearchThatTakesTooLongIsGivenUp() async {
        let slow = CloudFolder(account: { Data() }) {
            do {
                try await Task.sleep(for: .seconds(60))
            } catch {
                return nil
            }
            return URL.temporaryDirectory
        }
        let start = ContinuousClock.now
        #expect(await slow.find(within: .milliseconds(50)) == nil)
        #expect(start.duration(to: .now) < .seconds(5))
    }
}
