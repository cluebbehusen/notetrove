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

    @Test func theAppFolderIsUsedUntilAnotherIsChosen() throws {
        #expect(LibraryFolder(store).current().isDefault)
        let chosen = try LibraryFolder(store).choose(folder.appending(path: "Notes"))
        #expect(!chosen.isDefault)
        let next = LibraryFolder(store).current()
        #expect(!next.isDefault)
        #expect(next.privateCopies == chosen.privateCopies)
        #expect(LibraryFolder(store).useDefault().isDefault)
        #expect(LibraryFolder(store).current().isDefault)
    }

    /// Changes that haven't been sent yet are in the private copies.
    @Test func aRenamedLibraryKeepsItsPrivateCopies() throws {
        let chosen = try LibraryFolder(store).choose(folder.appending(path: "Notes"))
        let new = folder.appending(path: "Writing")
        try FileManager.default.moveItem(at: folder.appending(path: "Notes"), to: new)
        let renamed = LibraryFolder(store).current()
        #expect(renamed.url.lastPathComponent == "Writing")
        #expect(renamed.privateCopies == chosen.privateCopies)
        _ = LibraryFolder(store).useDefault()
        #expect(try LibraryFolder(store).choose(renamed.url).privateCopies == chosen.privateCopies)
    }

    @Test func aLibraryIsKnownAgainAfterItWasRenamedWhileAnotherWasInUse() throws {
        let other = folder.appending(path: "Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let folders = LibraryFolder(store)
        let chosen = try folders.choose(folder.appending(path: "Notes"))
        #expect(try folders.choose(other).privateCopies != chosen.privateCopies)
        let new = folder.appending(path: "Writing")
        try FileManager.default.moveItem(at: folder.appending(path: "Notes"), to: new)
        #expect(try folders.choose(new).privateCopies == chosen.privateCopies)
    }

    @Test func librariesDoNotSharePrivateCopies() throws {
        let other = folder.appending(path: "Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let folders = LibraryFolder(store)
        let one = try folders.choose(folder.appending(path: "Notes"))
        let two = try folders.choose(other)
        #expect(Set([one.privateCopies, two.privateCopies, folders.useDefault().privateCopies]).count == 3)
    }

    @Test func aLibraryThatIsGoneIsReportedAndNotForgotten() throws {
        _ = try LibraryFolder(store).choose(folder.appending(path: "Notes"))
        try FileManager.default.removeItem(at: folder.appending(path: "Notes"))
        let folders = LibraryFolder(store)
        #expect(folders.current().isDefault)
        #expect(folders.failure != nil)
        try FileManager.default.createDirectory(at: folder.appending(path: "Notes"), withIntermediateDirectories: true)
        #expect(!LibraryFolder(store).current().isDefault)
    }
}
