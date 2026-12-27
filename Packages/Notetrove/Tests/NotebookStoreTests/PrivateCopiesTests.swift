import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookStore

private let first = PageID.numbered(1)
private let left = stroke(10, x: 100, y: 100)
private let right = stroke(11, x: 300, y: 100)

/// When private copies are opened, recovered, and removed.
@Suite struct PrivateCopiesTests: LibraryTesting {
    let test: TestFolder
    let location: FolderLocation
    let library: Library

    init() throws {
        (test, location, library) = try Self.setUp()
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
            await library.close(opened)
        }
        try FileManager.default.createDirectory(
            at: test.url.appending(path: "Private/unfinished/notebook"),
            withIntermediateDirectories: true
        )
        try await library.cleanUp()
        #expect(Set(try copies.records().map(\.record.place)) == [mechanics, unsent])
        #expect(!FileManager.default.fileExists(atPath: test.url.appending(path: "Private/unfinished").path))
    }

    /// The notebook is in use the whole time, so its private copy stays.
    @Test func cleaningUpRemovesPageVersionsAfterAMonth() async throws {
        let opened = try await createMechanics()
        try await write(left, in: opened)
        #expect(try await opened.copy.earlierVersions(of: first).count == 1)
        let day: TimeInterval = 24 * 3600
        try await library.cleanUp(now: Date(timeIntervalSinceNow: 29 * day))
        #expect(try await opened.copy.earlierVersions(of: first).count == 1)
        try await library.cleanUp(now: Date(timeIntervalSinceNow: 31 * day))
        #expect(try await opened.copy.earlierVersions(of: first).isEmpty)
        #expect(try await opened.copy.ready(first).strokes.count == 1)
    }

    /// A sync service can bring back an old version long after everything was sent.
    @Test func cleaningUpSendsWhatTheLibraryHasLost() async throws {
        let copies = PrivateCopies(url: test.url.appending(path: "Private"))
        let opened = try await createMechanics()
        let page = test.url.appending(path: "Library/\(mechanics.path)/pages/\(first).json.gz")
        let old = try Data(contentsOf: page)
        try await write(left, in: opened)
        try await exchange(opened, mechanics)
        await library.close(opened)
        try old.write(to: page)
        var record = try #require(try copies.records().first).record
        record.lastOpened = .distantPast
        try copies.write(record, in: opened.folder)

        // It stays as long as the library can't be reached.
        let root = test.url.appending(path: "Library")
        let hidden = test.url.appending(path: "Hidden")
        try FileManager.default.moveItem(at: root, to: hidden)
        try await library.cleanUp()
        #expect(try copies.records().count == 1)
        try FileManager.default.moveItem(at: hidden, to: root)
        try await library.cleanUp()
        #expect(try copies.records().isEmpty)
        #expect(try await location.files(of: mechanics).strokeIDs.count == 1)
    }

    /// Someone opens a notebook for the first time in a long while, just when the cleanup exchanges it.
    @Test(arguments: [true, false])
    func writingDuringTheCleanupIsStillSent(closesAgain: Bool) async throws {
        let copies = PrivateCopies(url: test.url.appending(path: "Private"))
        let opened = try await createMechanics()
        let page = test.url.appending(path: "Library/\(mechanics.path)/pages/\(first).json.gz")
        let old = try Data(contentsOf: page)
        try await write(left, in: opened)
        try await exchange(opened, mechanics)
        await library.close(opened)
        // The library has lost something, so the cleanup has to write there.
        try old.write(to: page)
        var record = try #require(try copies.records().first).record
        record.lastOpened = .distantPast
        try copies.write(record, in: opened.folder)

        let interruption = Interruption()
        let again = Library(
            FailingLocation(location: location, interruption: interruption),
            privateCopies: test.url.appending(path: "Private")
        )
        interruption.set {
            let notebook = try await again.openNotebook(mechanics)
            try await write(right, in: notebook)
            if closesAgain { await again.close(notebook) }
        }
        try await again.cleanUp()
        #expect(try await again.unsentNotebooks() == [mechanics])
        let notebook = try await again.openNotebook(mechanics)
        _ = try await again.exchange(notebook)
        #expect(try await location.files(of: mechanics).strokeIDs.count == 2)
    }

    /// The page was damaged in the library after everything had been sent.
    @Test func cleaningUpKeepsTheLastReadableVersionOfAPage() async throws {
        let copies = PrivateCopies(url: test.url.appending(path: "Private"))
        let opened = try await createMechanics()
        try await write(left, in: opened)
        try await exchange(opened, mechanics)
        await library.close(opened)
        try test.put([], "Library/\(mechanics.path)/pages/\(first).json.gz")
        var record = try #require(try copies.records().first).record
        record.lastOpened = .distantPast
        try copies.write(record, in: opened.folder)
        try await library.cleanUp()
        #expect(try await PrivateCopy(at: opened.folder).ready(first).strokes.count == 1)
    }

    @Test func cleaningUpRemovesTheCopyOfADeletedNotebook() async throws {
        let copies = PrivateCopies(url: test.url.appending(path: "Private"))
        let opened = try await createMechanics()
        await library.close(opened)
        try await location.remove(mechanics)
        var record = try #require(try copies.records().first).record
        record.lastOpened = .distantPast
        try copies.write(record, in: opened.folder)
        try await library.cleanUp()
        #expect(try copies.records().isEmpty)
    }

    /// The app was ended after a page was written and before it was in its place.
    private func interruptASave() async throws -> OpenNotebook {
        let opened = try await createMechanics()
        await library.close(opened)
        let package = PackageFolder(opened.folder.appending(path: "notebook")) { step throws(FileError) in
            if step.hasPrefix("replace pages/") { throw .diskFull }
        }
        let device = opened.device
        await #expect(throws: StoreError.file(.diskFull)) {
            try await PrivateCopy(at: opened.folder, files: package).edit { $0.write(left, on: first, by: device) }
        }
        return opened
    }

    @Test func openingTakesInAnInterruptedSave() async throws {
        _ = try await interruptASave()
        let again = try await library.openNotebook(mechanics)
        #expect(try await again.copy.ready(first).strokes.count == 1)
        #expect(try await library.unsentNotebooks() == [mechanics])
        try await write(right, in: again)
        #expect(try await again.copy.ready(first).strokes.count == 2)
    }

    /// Later edits must not count as newer than what is still waiting to be taken in.
    @Test func anInterruptedSaveThatCannotBeTakenInYetIsNotLost() async throws {
        let opened = try await interruptASave()
        let pages = opened.folder.appending(path: "notebook/pages").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: pages)
        let again = try await library.openNotebook(mechanics)
        #expect(again.device != opened.device)
        #expect(try await again.copy.ready(first).strokes.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pages)
        try await write(right, in: again)
        try await write(stroke(12, x: 300, y: 300), in: again)
        try await exchange(again, mechanics)
        #expect(try await location.files(of: mechanics).strokeIDs.count == 3)
    }

    /// Otherwise a new notebook with the same name could get the edits of the old one.
    @Test func removesANotebookWithItsPrivateCopy() async throws {
        let copies = PrivateCopies(url: test.url.appending(path: "Private"))
        let opened = try await createMechanics()
        try await write(left, in: opened)
        await library.close(opened)
        try await library.remove(mechanics)
        #expect(await !location.exists(mechanics))
        #expect(try copies.records().isEmpty)
        #expect(try await library.unsentNotebooks().isEmpty)
    }

    /// The exchange works, but one page stays behind.
    @Test func aNotebookThatIsSentInPartIsNotRemoved() async throws {
        let opened = try await createMechanics()
        try await write(left, in: opened)
        await library.close(opened)
        try test.put([], "Library/\(mechanics.path)/pages/\(first).json.gz")
        await #expect(throws: StoreError.changesNotSent) { try await library.remove(mechanics) }
        #expect(await location.exists(mechanics))
        #expect(try await library.unsentNotebooks() == [mechanics])
    }

    @Test func aNotebookThatCannotBeSentIsNotRemoved() async throws {
        let opened = try await createMechanics()
        try await write(left, in: opened)
        await library.close(opened)
        let list = test.url.appending(path: "Library/\(mechanics.path)/notebook.json")
        try Data().write(to: list)
        await #expect(throws: StoreError.unreadablePageList(.empty)) { try await library.remove(mechanics) }
        #expect(await location.exists(mechanics))
        #expect(try await library.unsentNotebooks() == [mechanics])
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
}
