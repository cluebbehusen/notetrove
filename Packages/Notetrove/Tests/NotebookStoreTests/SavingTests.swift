import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookStore

private let first = PageID.numbered(1)
private let second = PageID.numbered(2)
private let left = stroke(10, x: 100, y: 100)
private let right = stroke(11, x: 300, y: 100)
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

    @Test func aDeletedPageIsInTheHistoryAsItWasLast() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        try await copy.edit { $0.write(left, on: first, by: "a") }
        try await copy.edit { $0.write(right, on: first, by: "a") }
        try await copy.edit { $0.deletePage(first, by: "a", at: time) }
        #expect(await copy.page(first) == .missing)
        #expect(await copy.pageList.pages == [second])
        let earlier = try await copy.earlierVersions(of: first).map { try $0.load().strokes.count }
        #expect(earlier.sorted() == [0, 2])
    }

    @Test func aPageThatWasReplacedMeanwhileIsMerged() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        var page = try await copy.ready(first)
        try await copy.edit { $0.write(right, on: first, by: "b") }
        page.strokes.append(left)
        page.clock = page.clock.advanced(by: "a")
        let report = try await copy.save([page])
        #expect(report.changedPages == [first])
        #expect(report.notes == [.combined(first)])
        #expect(try await copy.ready(first).strokes.count == 2)
    }

    /// Both orders of the ids, because pages used to be written in the order of their ids.
    @Test(arguments: [(first, second), (second, first)])
    func stoppingASaveNeverLosesInkThatMoves(from source: PageID, to target: PageID) async throws {
        var stop = 0
        var isFinished = false
        while !isFinished {
            let test = try TestFolder()
            let prepared = try test.privateCopy(of: notebook(1, 2))
            try await prepared.edit { $0.write(left, on: source, by: "a") }
            let steps = Counter()
            let current = stop
            let folder = test.url.appending(path: "private")
            let files = PackageFolder(folder.appending(path: "notebook")) { step throws(FileError) in
                if steps.next() == current { throw .failed(name: step, code: EINTR) }
            }
            let copy = try PrivateCopy(at: folder, files: files)
            var (from, to) = (try await copy.ready(source), try await copy.ready(target))
            to.strokes = from.strokes
            to.clock = to.clock.advanced(by: "a")
            from.strokes = []
            from.erasedStrokes = [StrokeID(value: 10)]
            from.clock = from.clock.advanced(by: "a")
            do {
                _ = try await copy.save([to, from])
                isFinished = true
            } catch {
                stop += 1
            }
            #expect(try await PrivateCopy(at: folder).notebook.strokeIDs == [StrokeID(value: 10)], "stopped at \(stop)")
        }
        #expect(stop > 4)
    }

    @Test func inkIsNotRemovedIfItsNewPageCannotBeWritten() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        try await copy.edit { $0.write(left, on: first, by: "a") }
        var (from, to) = (try await copy.ready(first), try await copy.ready(second))
        to.strokes = from.strokes
        to.setSize(width: .infinity, height: 1)
        to.clock = to.clock.advanced(by: "a")
        from.strokes = []
        from.clock = from.clock.advanced(by: "a")
        let report = try await copy.save([to, from])
        #expect(Set(report.problems.map(\.page)) == [first, second])
        #expect(try await copy.ready(first).strokes.count == 1)
    }

    /// The page list can be on the disk although the save has failed. The next save must not undo it.
    @Test func aPageListFromAFailedSaveSurvives() async throws {
        _ = try test.privateCopy(of: notebook(1))
        let folder = test.url.appending(path: "private")
        let files = PackageFolder(folder.appending(path: "notebook")) { step throws(FileError) in
            if step == "check notebook.json" { throw .failed(name: step, code: EINTR) }
        }
        let copy = try PrivateCopy(at: folder, files: files)
        await #expect(throws: StoreError.self) {
            try await copy.edit { notebook in notebook.editPageList(by: "a") { $0.tags = ["exam"] } }
        }
        var page = try await copy.ready(first)
        page.strokes.append(left)
        page.clock = page.clock.advanced(by: "a")
        _ = try await copy.save([page])
        #expect(await copy.pageList.tags == ["exam"])
        #expect(try PackageFolder(folder.appending(path: "notebook")).notebook().pageList.tags == ["exam"])
    }

    /// Both forms of a page file are allowed, and an interrupted change between them can leave both.
    @Test func bothFormsOfAPageAreMerged() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let plain = page(right, clock: VersionVector().advanced(by: "b"))
        try test.put(try DocumentFile.write(plain, compressed: false), "private/notebook/pages/\(first).json")
        try await copy.edit { $0.write(left, on: first, by: "a") }
        #expect(try await copy.notebook.strokeIDs.count == 2)
        #expect(try test.names(in: "private/notebook") == ["notebook.json", "pages/\(first).json.gz"])
    }

    /// Without the mark, nobody would know that the library lacks something. So nothing is saved without it.
    @Test func aSaveNeedsTheMarkThatSomethingIsUnsent() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        let folder = test.url.appending(path: "private").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { chmod(folder, 0o700) }
        await #expect(throws: StoreError.self) {
            try await copy.edit { $0.write(left, on: first, by: "a") }
        }
        chmod(folder, 0o700)
        #expect(try await copy.ready(first).strokes.isEmpty)
        try await copy.edit { $0.write(left, on: first, by: "a") }
        #expect(await copy.hasUnsentChanges)
    }

    @Test func historyThatCannotBeWrittenDoesNotStopASave() async throws {
        let copy = try test.privateCopy(of: notebook(1))
        try test.put([1], "private/history")
        var page = try await copy.ready(first)
        page.strokes.append(left)
        page.clock = page.clock.advanced(by: "a")
        let report = try await copy.save([page])
        guard case .notInHistory? = report.problems.first?.reason else {
            Issue.record("wrong problems: \(report.problems)")
            return
        }
        #expect(try await copy.ready(first) == page)
    }

    @Test func missingAndUnusablePagesAreNotBlank() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        try test.put([], "private/notebook/pages/\(first).json.gz")
        try FileManager.default.removeItem(at: test.url.appending(path: "private/notebook/pages/\(second).json.gz"))
        #expect(await copy.page(first) == .unusable(.unreadable(.empty)))
        #expect(await copy.page(second) == .missing)
    }

    @Test func onePageThatCannotBeWrittenDoesNotHoldUpTheOthers() async throws {
        let copy = try test.privateCopy(of: notebook(1, 2))
        var (one, two) = (try await copy.ready(first), try await copy.ready(second))
        one.setSize(width: .infinity, height: 1)
        one.clock = one.clock.advanced(by: "a")
        two.strokes.append(left)
        two.clock = two.clock.advanced(by: "a")
        let report = try await copy.save([one, two])
        #expect(report.problems.map(\.page) == [first])
        #expect(try await copy.notebook.strokeIDs == [StrokeID(value: 10)])
        #expect(try await copy.ready(first) == page())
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
