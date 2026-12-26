import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookStore

private let first = PageID.numbered(1)
private let second = PageID.numbered(2)
private let left = stroke(10, x: 100, y: 100)
private let right = stroke(11, x: 300, y: 100)
private let overlapping = stroke(12, x: 105, y: 105)
private let time = "2026-12-26T12:00:00Z"

@Suite struct ExchangeTests {
    /// Someone moves the notebook in a file manager while it is exchanged. There must not be two of them afterwards.
    @Test func aMovedNotebookIsNotMadeAgain() async throws {
        let test = try TestFolder()
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        let moved = PackageFolder(test.url.appending(path: "moved"))
        let moving = InterruptingFiles(files: shared) {
            if FileManager.default.fileExists(atPath: shared.url.path) {
                try FileManager.default.moveItem(at: shared.url, to: moved.url)
            }
        }
        try await copy.edit { $0.write(stroke(10, x: 100, y: 100), on: .numbered(1), by: "a") }
        await #expect(throws: StoreError.sharedNotebookIsGone) { try await copy.exchange(with: moving) }
        #expect(!FileManager.default.fileExists(atPath: shared.url.path))
        #expect(await copy.hasUnsentChanges)
        _ = try await copy.exchange(with: moved)
        #expect(try await moved.strokeIDs.count == 1)
    }

    /// Another notebook can have been put in the place of this one, and arrives file by file.
    @Test func aNotebookWithoutItsPageListIsLeftAlone() async throws {
        let test = try TestFolder()
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        let list = shared.url.appending(path: "notebook.json")
        let contents = try Data(contentsOf: list)
        try FileManager.default.removeItem(at: list)
        try await copy.edit { $0.write(stroke(10, x: 100, y: 100), on: .numbered(1), by: "a") }
        await #expect(throws: StoreError.file(.notDownloaded("notebook.json"))) {
            try await copy.exchange(with: shared)
        }
        #expect(try await shared.strokeIDs.isEmpty)
        #expect(await copy.hasUnsentChanges)
        try contents.write(to: list)
        _ = try await copy.exchange(with: shared)
        #expect(try await shared.strokeIDs.count == 1)
    }

    /// A sync service keeps both versions of a page. Merging them can add a page, and someone has to hear about that.
    @Test func mergingAConflictOfTheSyncServiceIsReported() async throws {
        let test = try TestFolder()
        var current = notebook(1)
        current.write(stroke(10, x: 100, y: 100), on: .numbered(1), by: "a")
        let copy = try test.privateCopy(of: current)
        let shared = try test.putNotebook(current)
        var conflict = notebook(1)
        conflict.write(stroke(11, x: 101, y: 101), on: .numbered(1), by: "b")
        let other = try #require(conflict.pages[.numbered(1)])
        try test.put(DocumentFile.write(other), "shared/pages/\(other.id) (conflicted copy).json.gz")
        let report = try await copy.exchange(with: shared)
        #expect(await copy.pageList.pages.count == 2)
        #expect(report.notes.contains { if case .keptBoth = $0 { true } else { false } })
        #expect(report.notes.count == 1)
        #expect(try await copy.exchange(with: shared).notes.isEmpty)
    }

    private let test: TestFolder

    init() throws {
        test = try TestFolder()
    }

    @Test func bothSidesGetTheEditsOfTheOther() async throws {
        var theirs = notebook(1, 2)
        let copy = try test.privateCopy(of: theirs)
        theirs.write(right, on: second, by: "b")
        let shared = try test.putNotebook(theirs)
        try await copy.edit { $0.write(left, on: first, by: "a") }

        let result = try await copy.exchange(with: shared)
        #expect(result.changedPages == [second])
        #expect(result.problems.isEmpty)
        #expect(await !copy.hasUnsentChanges)
        #expect(try await copy.notebook == shared.notebook())
        #expect(try shared.notebook().strokeIDs == [StrokeID(value: 10), StrokeID(value: 11)])
    }

    @Test func anotherExchangeChangesNothing() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        let shared = try test.putNotebook(notebook(1, 2))
        try await copy.edit { $0.write(left, on: first, by: "a") }
        _ = try await copy.exchange(with: shared)
        let before = try shared.list()
        let result = try await copy.exchange(with: shared)
        #expect(result.changedPages.isEmpty)
        #expect(try shared.list() == before)
    }

    @Test func aConflictKeepsBothPages() async throws {
        var theirs = notebook(1)
        let copy = try test.privateCopy(of: theirs)
        theirs.write(overlapping, on: first, by: "b")
        let shared = try test.putNotebook(theirs)
        try await copy.edit { $0.write(left, on: first, by: "a") }
        _ = try await copy.exchange(with: shared)
        #expect(try shared.notebook().pages.count == 2)
        #expect(try await copy.notebook == shared.notebook())
        #expect(try await copy.earlierVersions(of: first).isEmpty == false)
    }

    @Test func versionsFromASyncServiceAreMergedAndRemoved() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        let shared = try test.putNotebook(notebook(1, 2))
        var other = notebook(1, 2)
        other.write(left, on: first, by: "b")
        other.editPageList(by: "b") { $0.pages = [second, first] }
        try test.put(
            DocumentFile.write(try #require(other.pages[first])),
            "shared/pages/\(first) (conflicted copy).json.gz"
        )
        try test.put(try DocumentFile.write(other.pageList), "shared/notebook 2.json")
        _ = try await copy.exchange(with: shared)
        #expect(try shared.notebook().pageList.pages == [second, first])
        #expect(try shared.notebook().strokeIDs == [StrokeID(value: 10)])
        #expect(try shared.list().count == 3)
    }

    @Test func leftoversOfInterruptedSavesAreMergedOrRemoved() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        let complete = page(left, clock: VersionVector().advanced(by: "b"))
        try test.put(try DocumentFile.write(complete), "shared/pages/.\(first).json.gz.0000000a.tmp", age: 7200)
        try test.put([1, 2], "shared/pages/.\(first).json.gz.0000000b.tmp", age: 7200)
        try test.put([1, 2], "shared/pages/.\(first).json.gz.0000000c.tmp")
        try test.put([1, 2], "shared/.journal.json.0000000d.tmp", age: 7200)
        _ = try await copy.exchange(with: shared)
        #expect(try shared.notebook().strokeIDs == [StrokeID(value: 10)])
        #expect(
            try shared.list().map(\.name) == [
                ".journal.json.0000000d.tmp", "notebook.json", "pages/.\(first).json.gz.0000000c.tmp",
                "pages/\(first).json.gz",
            ]
        )
    }

    /// A temporary file of a cleanup is found again, whatever the file was called before.
    @Test func aConflictFileThatArrivesDuringTheCleanupIsNotForgotten() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        let newer = page(left, clock: VersionVector().advanced(by: "b"))
        try test.put(
            try DocumentFile.write(newer),
            "shared/pages/.\(first) (conflicted copy).json.gz.0a1b2c3d.tmp",
            age: 7200
        )
        _ = try await copy.exchange(with: shared)
        #expect(try shared.notebook().strokeIDs == [StrokeID(value: 10)])
        #expect(try shared.list().count == 2)
    }

    @Test func aCompleteLeftoverWithAnInvalidFieldStays() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        let name = "shared/pages/.\(first).json.gz.0a1b2c3d.tmp"
        try test.put(Array(#"{"format":"notetrove-page","version":"0.1","id":"1","clock":{}}"#), name, age: 7200)
        let report = try await copy.exchange(with: shared)
        #expect(report.problems.map(\.reason) == [.unreadable(.invalidField("id"))])
        #expect(try !test.bytes(name).isEmpty)
    }

    @Test func changingTheFormOfPageFilesConvertsThem() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        var theirs = notebook(1, 2)
        theirs.write(left, on: first, by: "b")
        theirs.pageList = try theirs.pageList.storingPagesPlain(by: "b")
        let shared = try test.putNotebook(theirs)
        _ = try await copy.exchange(with: shared)
        _ = try await copy.exchange(with: shared)
        #expect(try await copy.notebook == theirs)
        #expect(try shared.notebook() == theirs)
        #expect(try test.names(in: "private/notebook").contains("pages/\(first).json"))
        #expect(try test.names(in: "private/notebook").contains("pages/\(first).json.gz") == false)
    }

    /// While an exchange waits for the shared notebook, a save can fail halfway.
    @Test func aSaveThatFailsDuringAnExchangeStaysUnsent() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        try await copy.edit { $0.write(left, on: first, by: "a") }
        var bad = notebook(1, 2)
        bad.pageList.pages.append(first)
        let list = bad.pageList
        let waiting = InterruptingFiles(files: shared) { _ = try await copy.save([], pageList: list) }
        _ = try await copy.exchange(with: waiting)
        #expect(await copy.hasUnsentChanges)
    }

    /// The first attempt has already saved the page of the other device when the second one starts.
    @Test func aRepeatedExchangeStillReportsWhatHasChanged() async throws {
        var theirs = notebook(1, 2)
        let copy = try test.privateCopy(of: theirs)
        theirs.write(right, on: second, by: "b")
        let shared = try test.putNotebook(theirs)
        try await copy.edit { $0.write(left, on: first, by: "a") }
        let attempts = Counter()
        let files = InterruptingFiles(files: shared) {
            if attempts.next() == 0 { throw FileError.changed("a") }
        }
        #expect(try await copy.exchange(with: files).changedPages == [second])
    }

    @Test(arguments: [[], Array("damaged"), Array(#"{"format":"notetrove-page","version":"9.0"}"#)] as [[UInt8]])
    func anUnusableFileIsNeverReplaced(contents: [UInt8]) async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        let shared = try test.putNotebook(notebook(1, 2))
        let name = "shared/pages/\(first).json.gz"
        try test.put(contents, name)
        try await copy.edit { notebook in
            notebook.write(left, on: first, by: "a")
            notebook.write(right, on: second, by: "a")
        }
        let result = try await copy.exchange(with: shared)
        #expect(result.problems.map(\.page) == [first])
        #expect(try test.bytes(name) == contents)
        #expect(try await copy.notebook.strokeIDs.count == 2)
        #expect(await copy.hasUnsentChanges)
        #expect(try DocumentFile.readPage(test.bytes("shared/pages/\(second).json.gz")).strokes.count == 1)

        try await copy.edit { $0.deletePage(first, by: "a", at: time) }
        _ = try await copy.exchange(with: shared)
        #expect(try test.bytes(name) == contents)
    }

    @Test func anUnusablePageListIsNeverReplaced() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        try test.put([], "shared/notebook.json")
        try await copy.edit { $0.write(left, on: first, by: "a") }
        await #expect(throws: StoreError.unreadablePageList(.empty)) { try await copy.exchange(with: shared) }
        #expect(try test.bytes("shared/notebook.json").isEmpty)
        #expect(try await shared.strokeIDs.isEmpty)
        #expect(await copy.hasUnsentChanges)
    }

    @Test func aNotebookThatIsGoneIsNotWrittenAgain() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let gone = PackageFolder(test.url.appending(path: "gone"))
        await #expect(throws: StoreError.sharedNotebookIsGone) { try await copy.exchange(with: gone) }
        #expect(!FileManager.default.fileExists(atPath: gone.url.path))
    }

    @Test func filesOfOtherNotebooksAreLeftAlone() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        let other = Notebook(pageList: PageList(id: NotebookID(), pages: []), pages: [:])
        try test.put(try DocumentFile.write(other.pageList), "shared/notebook 2.json")
        try test.put(try DocumentFile.write(page(id: .numbered(5))), "shared/pages/draft.json.gz")
        try await copy.edit { $0.write(left, on: first, by: "a") }
        let result = try await copy.exchange(with: shared)
        #expect(result.problems.map(\.reason) == [.otherNotebook, .belongsToNoPage])
        #expect(await !copy.hasUnsentChanges)
        #expect(try shared.list().count == 4)
    }

    @Test func aDifferentNotebookIsLeftAlone() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let other = Notebook(pageList: PageList(id: NotebookID(), pages: []), pages: [:])
        let shared = try test.putNotebook(other)
        await #expect(throws: StoreError.differentNotebook) { try await copy.exchange(with: shared) }
        #expect(try shared.notebook() == other)
    }

    @Test func assetsAreExchangedUnlessTheyAreDamaged() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        let intact = "assets/9f64a747e1b97f131fabb6b447296c9b6f0201e79fb3c5356e6c77e89b6a806a.png"
        let mine = "assets/dbc1b4c900ffe48d575b5da5c638040125f65db0fe3e24494b76ea986457d986.png"
        let damaged = "assets/" + String(repeating: "0", count: 64) + ".png"
        try test.put([1, 2, 3, 4], "shared/" + intact)
        try test.put([2], "private/notebook/" + mine)
        try test.put([5], "shared/" + damaged)
        let report = try await copy.exchange(with: shared)
        #expect(try test.bytes("private/notebook/" + intact) == [1, 2, 3, 4])
        #expect(try test.bytes("shared/" + mine) == [2])
        #expect(!FileManager.default.fileExists(atPath: test.url.appending(path: "private/notebook/" + damaged).path))
        #expect(report.problems == [FileProblem(name: damaged, page: nil, reason: .damagedAsset)])
    }

    /// The files of a conflict version disappear when it is settled.
    @Test func anAssetThatOnlyAConflictVersionHasIsKept() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let shared = try test.putNotebook(notebook(1))
        let name = "assets/9f64a747e1b97f131fabb6b447296c9b6f0201e79fb3c5356e6c77e89b6a806a.png"
        try test.put([1, 2, 3, 4], "conflict/" + name)
        let files = FilesWithConflict(files: shared, conflict: PackageFolder(test.url.appending(path: "conflict")))
        _ = try await copy.exchange(with: files)
        #expect(try test.bytes("shared/" + name) == [1, 2, 3, 4])
        #expect(try test.bytes("private/notebook/" + name) == [1, 2, 3, 4])
    }

    /// A private copy from a backup is older than what the device has sent. It has a new device id then.
    @Test func anOldPrivateCopyLosesNothing() async throws {
        let shared = try test.putNotebook(notebook(1))
        let copy = try test.privateCopy(of: notebook(1))
        try await copy.edit { $0.write(left, on: first, by: "a") }
        _ = try await copy.exchange(with: shared)

        let restored = try test.privateCopy(of: notebook(1), "restored")
        try await restored.edit { $0.write(right, on: first, by: "c") }
        _ = try await restored.exchange(with: shared)
        #expect(try shared.notebook().strokeIDs == [StrokeID(value: 10), StrokeID(value: 11)])
    }
}
