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

@Suite struct SavingTests {
    private let test: TestFolder

    init() throws {
        test = try TestFolder()
    }

    @Test func aSavedPageIsThereAfterOpeningAgain() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        #expect(await !copy.hasUnsentChanges)
        try await copy.edit { $0.write(left, on: first, by: "a") }
        let again = try PrivateCopy(at: test.url.appending(path: "private"))
        #expect(try await again.notebook.strokeIDs == [StrokeID(value: 10)])
        #expect(await again.hasUnsentChanges)
    }

    @Test func deletingAPageRemovesItsFileAndKeepsItInTheHistory() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        try await copy.edit { $0.write(left, on: first, by: "a") }
        try await copy.edit { $0.deletePage(first, by: "a", at: time) }
        #expect(try await copy.page(first) == .missing)
        #expect(await copy.pageList.pages == [second])
        #expect(try await copy.earlierVersions(of: first).isEmpty == false)
    }

    @Test func aPageThatWasReplacedMeanwhileIsMerged() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        guard case .ready(var page) = try await copy.page(first) else { return }
        try await copy.edit { $0.write(right, on: first, by: "b") }
        page.strokes.append(left)
        page.clock = page.clock.advanced(by: "a")
        let state = try await copy.save([page])
        #expect(state.replacedPages[first]?.strokes.count == 2)
        #expect(state.notes == [.combined(first)])
    }

    /// The merge must not take the copy for missing and make it again, just because it isn't part of this save.
    @Test func aPageCanGetTheContentsOfItsConflictCopy() async throws {
        var theirs = notebook(1)
        let copy = try test.privateCopy(of: theirs)
        theirs.write(overlapping, on: first, by: "b")
        try await copy.edit { $0.write(left, on: first, by: "a") }
        _ = try await copy.exchange(with: try test.putNotebook(theirs))
        let other = try #require(try await copy.notebook.pages.values.first { $0.conflictOf == first })
        try await copy.edit { notebook in
            notebook.edit(first, by: "a") { $0.strokes = other.strokes }
        }
        #expect(try await copy.notebook.pages[first]?.strokes == other.strokes)
        #expect(try await copy.page(other.id) == .ready(other))
    }

    @Test func onePageThatCannotBeWrittenDoesNotHoldUpTheOthers() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        guard case .ready(var one) = try await copy.page(first), case .ready(var two) = try await copy.page(second)
        else {
            return
        }
        one.setSize(width: .infinity, height: 1)
        one.clock = one.clock.advanced(by: "a")
        two.strokes.append(left)
        two.clock = two.clock.advanced(by: "a")
        let state = try await copy.save([one, two])
        #expect(state.problems.map(\.page) == [first])
        #expect(try await copy.notebook.strokeIDs == [StrokeID(value: 10)])
        #expect(try await copy.page(first) == .ready(page()))
    }

    @Test func missingAndUnusablePagesAreNotBlank() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        try test.put([], "private/notebook/pages/\(first).json.gz")
        try FileManager.default.removeItem(at: test.url.appending(path: "private/notebook/pages/\(second).json.gz"))
        #expect(try await copy.page(first) == .unusable(.unreadable(.empty)))
        #expect(try await copy.page(second) == .missing)
    }

    @Test func aNotebookWithoutAReadablePageListIsNotOpened() throws {
        try test.put([], "private/notebook/notebook.json")
        #expect(throws: StoreError.unreadablePageList(.empty)) {
            try PrivateCopy(at: test.url.appending(path: "private"))
        }
        #expect(throws: StoreError.file(.notFound("notebook.json"))) {
            try FileManager.default.removeItem(at: test.url.appending(path: "private/notebook/notebook.json"))
            _ = try PrivateCopy(at: test.url.appending(path: "private"))
        }
    }
}

@Suite struct ExchangeTests {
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
        #expect(Set(result.replacedPages.keys) == [second])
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
        #expect(result.replacedPages.isEmpty)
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
        let result = try await copy.exchange(with: shared)
        #expect(result.problems.map(\.name) == ["notebook.json"])
        #expect(try test.bytes("shared/notebook.json").isEmpty)
        #expect(try DocumentFile.readPage(test.bytes("shared/pages/\(first).json.gz")).strokes.count == 1)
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
        _ = try await copy.exchange(with: shared)
        #expect(try test.bytes("private/notebook/" + intact) == [1, 2, 3, 4])
        #expect(try test.bytes("shared/" + mine) == [2])
        #expect(!FileManager.default.fileExists(atPath: test.url.appending(path: "private/notebook/" + damaged).path))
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

@Suite struct InterruptionTests {
    /// Stops an exchange before each of its steps, on either side, and starts the app again.
    @Test(arguments: [true, false])
    func stoppingAnExchangeAnywhereLosesNothing(inPrivateCopy: Bool) async throws {
        var stops = 0
        while try await !finishes(stoppingAt: stops, inPrivateCopy: inPrivateCopy) {
            stops += 1
        }
        #expect(stops > 6)
    }

    private func finishes(stoppingAt stop: Int, inPrivateCopy: Bool) async throws -> Bool {
        let test = try TestFolder()
        var theirs = notebook(1, 2, 3)
        let prepared = try test.privateCopy(of: theirs)
        theirs.write(overlapping, on: first, by: "b")
        theirs.write(right, on: second, by: "b")
        let shared = try test.putNotebook(theirs)
        try await prepared.edit { notebook in
            notebook.write(left, on: first, by: "a")
            notebook.write(stroke(13, x: 10, y: 500), on: second, by: "a")
            notebook.deletePage(.numbered(3), by: "a", at: time)
        }

        let steps = Counter()
        func stopping(_ folder: PackageFolder) -> PackageFolder {
            PackageFolder(folder.url) { step throws(FileError) in
                if steps.next() == stop { throw .failed(name: step, code: EINTR) }
            }
        }
        let folder = test.url.appending(path: "private")
        let own = PackageFolder(folder.appending(path: "notebook"))
        let copy = try PrivateCopy(at: folder, files: inPrivateCopy ? stopping(own) : own)
        var isFinished = true
        do {
            _ = try await copy.exchange(with: inPrivateCopy ? shared : stopping(shared))
        } catch {
            isFinished = false
        }

        let expected: Set<StrokeID> = Set([10, 11, 12, 13].map { StrokeID(value: $0) })
        #expect(try own.notebook().merged(with: shared.notebook()).0.strokeIDs == expected, "stopped at \(stop)")
        let again = try PrivateCopy(at: folder)
        _ = try await again.exchange(with: shared)
        #expect(try shared.notebook().strokeIDs == expected, "stopped at \(stop)")
        #expect(try shared.notebook().pageList.pages.contains(.numbered(3)) == false)
        #expect(try await again.notebook == shared.notebook())
        return isFinished
    }
}

@Suite struct UnreliableCloudTests {
    /// Three devices edit while the service delays, reverts, and drops files. Once it works again, all have everything.
    @Test(arguments: 0..<8 as Range<UInt64>)
    func nothingIsLost(seed: UInt64) async throws {
        let test = try TestFolder()
        let cloud = UnreliableCloud(seed: seed)
        let start = try test.putNotebook(notebook(1, 2, 3))
        let changes = try start.list().map {
            FileChange.write(name: $0.name, contents: try start.read($0), replacing: nil)
        }
        try await UnreliableFiles(cloud: cloud, device: 0).apply(changes)
        let copies = try (0..<3).map { try test.privateCopy(of: notebook(1, 2, 3), "device \($0)", flushes: false) }

        var random = SeededGenerator(seed: seed + 1000)
        var number = 1
        for _ in 0..<40 {
            let device = Int.random(in: 0..<3, using: &random)
            if Bool.random(using: &random) {
                let id = PageID.numbered(Int.random(in: 1...3, using: &random))
                let new = stroke(
                    number,
                    x: Int.random(in: 0..<12, using: &random) * 40,
                    y: Int.random(in: 0..<16, using: &random) * 40
                )
                number += 1
                try await copies[device].edit { $0.write(new, on: id, by: DeviceID(value: UInt32(device + 1))) }
            } else {
                do {
                    _ = try await copies[device].exchange(with: UnreliableFiles(cloud: cloud, device: device))
                } catch StoreError.keepsChanging, StoreError.sharedNotebookIsGone {
                    continue
                }
            }
        }
        cloud.becomeReliable()
        for _ in 0..<4 {
            for (device, copy) in copies.enumerated() {
                _ = try await copy.exchange(with: UnreliableFiles(cloud: cloud, device: device))
            }
        }
        let expected = try await copies[0].notebook
        #expect(expected.strokeIDs == Set((1..<number).map { StrokeID(value: UInt32($0)) }))
        for copy in copies {
            #expect(try await copy.notebook == expected)
            #expect(await !copy.hasUnsentChanges)
        }
    }
}
