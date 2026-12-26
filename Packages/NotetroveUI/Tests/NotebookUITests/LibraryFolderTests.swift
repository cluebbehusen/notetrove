import Foundation
import Testing

@testable import NotebookUI

@MainActor
@Suite final class LibraryFolderTests {
    private let folder = FileManager.default.temporaryDirectory.appending(
        path: "LibraryFolderTests-\(UUID().uuidString)"
    )
    private let store: UserDefaults
    private let storeName = "LibraryFolderTests-\(UUID().uuidString)"

    private var library: LibraryFolder {
        LibraryFolder(store, cloud: .local(folder.appending(path: "Cloud")) { nil })
    }

    init() throws {
        store = try #require(UserDefaults(suiteName: storeName))
        try FileManager.default.createDirectory(at: folder.appending(path: "Notes"), withIntermediateDirectories: true)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: storeName)
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            print("could not remove \(folder.path): \(error)")
        }
    }

    @Test func theAppFolderIsUsedUntilAnotherIsChosen() async throws {
        #expect(await library.current().kind == .device)
        let chosen = try library.choose(folder.appending(path: "Notes"))
        #expect(chosen.kind == .chosen)
        let next = await library.current()
        #expect(next.kind == .chosen)
        #expect(next.privateCopies == chosen.privateCopies)
        #expect(library.useDevice().kind == .device)
        #expect(await library.current().kind == .device)
    }

    /// Changes that haven't been sent yet are in the private copies.
    @Test func aRenamedLibraryKeepsItsPrivateCopies() async throws {
        let chosen = try library.choose(folder.appending(path: "Notes"))
        let new = folder.appending(path: "Writing")
        try FileManager.default.moveItem(at: folder.appending(path: "Notes"), to: new)
        let renamed = await library.current()
        #expect(renamed.url.lastPathComponent == "Writing")
        #expect(renamed.privateCopies == chosen.privateCopies)
        _ = library.useDevice()
        #expect(try library.choose(renamed.url).privateCopies == chosen.privateCopies)
    }

    @Test func aLibraryIsKnownAgainAfterItWasRenamedWhileAnotherWasInUse() async throws {
        let other = folder.appending(path: "Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let folders = library
        let chosen = try folders.choose(folder.appending(path: "Notes"))
        #expect(try folders.choose(other).privateCopies != chosen.privateCopies)
        let new = folder.appending(path: "Writing")
        try FileManager.default.moveItem(at: folder.appending(path: "Notes"), to: new)
        #expect(try folders.choose(new).privateCopies == chosen.privateCopies)
    }

    @Test func librariesDoNotSharePrivateCopies() async throws {
        let other = folder.appending(path: "Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let folders = library
        let one = try folders.choose(folder.appending(path: "Notes"))
        let two = try folders.choose(other)
        #expect(Set([one.privateCopies, two.privateCopies, folders.useDevice().privateCopies]).count == 3)
    }

    @Test func aLibraryThatIsGoneIsReportedAndNotForgotten() async throws {
        _ = try library.choose(folder.appending(path: "Notes"))
        try FileManager.default.removeItem(at: folder.appending(path: "Notes"))
        let folders = library
        #expect(await folders.current().kind == .device)
        #expect(folders.failure != nil)
        try FileManager.default.createDirectory(at: folder.appending(path: "Notes"), withIntermediateDirectories: true)
        #expect(await library.current().kind == .chosen)
    }
}
