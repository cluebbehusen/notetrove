import Foundation
import TestSupport
import Testing

@testable import NotebookFormat

private let first = PageID.numbered(1)
private let second = PageID.numbered(2)
private let left = stroke(10, x: 100, y: 100)
private let right = stroke(11, x: 300, y: 100)
private let overlapping = stroke(12, x: 105, y: 105)
private let time = "2026-12-26T12:00:00Z"

private func mergedBothWays(_ a: Notebook, _ b: Notebook) throws -> (Notebook, notes: [MergeNote]) {
    let result = try a.merged(with: b)
    let reversed = try b.merged(with: a)
    #expect(result.0 == reversed.0)
    #expect(result.notes == reversed.notes)
    return result
}

@Suite struct MergeCaseTests {
    /// The cases were computed by the reference implementation.
    @Test func givesTheExpectedResults() throws {
        let text = String(decoding: try FormatFolder.bytes("merge-cases.jsonl"), as: UTF8.self)
        let lines = text.split(separator: "\n")
        #expect(!lines.isEmpty)
        for line in lines {
            let fields = try #require(try JSONParser.parse([UInt8](line.utf8)).object)
            let a = try notebook(from: fields["a"])
            let b = try notebook(from: fields["b"])
            let expected = try notebook(from: fields["expected"])
            let name = fields["name"]?.string ?? ""
            #expect(try a.merged(with: b).0 == expected, Comment(rawValue: name))
            #expect(try b.merged(with: a).0 == expected, Comment(rawValue: name))
        }
    }

    private func notebook(from json: JSONValue?) throws -> Notebook {
        let fields = try #require(json?.object)
        let pages = try #require(fields["pages"]?.object)
        let loaded = try pages.keys.map { try Page(try #require(pages[$0])) }
        return Notebook(
            pageList: try PageList(try #require(fields["pageList"])),
            pages: Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        )
    }
}

@Suite struct PageConflictTests {
    @Test func combinesWritingInDifferentPlaces() throws {
        var (a, b) = (notebook(1), notebook(1))
        a.write(left, on: first, by: "a")
        b.write(right, on: first, by: "b")
        let (merged, notes) = try mergedBothWays(a, b)
        #expect(merged.pages.count == 1)
        #expect(merged.strokeIDs == [StrokeID(value: 10), StrokeID(value: 11)])
        #expect(notes == [.combined(first)])
    }

    @Test func keepsBothPagesIfWritingOverlaps() throws {
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.write(left, on: first, by: "a")
        b.write(overlapping, on: first, by: "b")
        let (merged, notes) = try mergedBothWays(a, b)
        let copy = try #require(merged.pages.values.first { $0.conflictOf == first })
        #expect(merged.pageList.pages == [first, copy.id, second])
        #expect(merged.strokeIDs == [StrokeID(value: 10), StrokeID(value: 12)])
        #expect(notes == [.keptBoth(first, copy: copy.id)])
    }

    @Test func theSameEditOnTwoDevicesIsNoConflict() throws {
        var (a, b) = (notebook(1), notebook(1))
        a.write(left, on: first, by: "a")
        b.write(left, on: first, by: "b")
        let (merged, notes) = try mergedBothWays(a, b)
        #expect(merged.pages[first]?.clock == VersionVector(["a": 1, "b": 1]))
        #expect(notes.isEmpty)
    }

    /// Someone can decide to keep a copy as an ordinary page. That edit changes nothing but `conflictOf`.
    @Test func theNewerOriginOfACopyIsKept() throws {
        let copy = page(left, clock: VersionVector(["a": 1])).copy(as: second, clock: VersionVector(["a": 1]))
        var kept = copy.fields
        kept["conflictOf"] = nil
        kept["clock"] = ["aaaaaaaa": 2]
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.pages[second] = copy
        b.pages[second] = try Page(.object(kept))
        #expect(try mergedBothWays(a, b).0.pages[second]?.conflictOf == nil)

        kept["clock"] = ["bbbbbbbb": 1]
        b.pages[second] = try Page(.object(kept))
        #expect(try mergedBothWays(a, b).0.pages[second]?.conflictOf == first)
    }

    @Test func anOldVersionDoesNotOutrankAnEditedCopy() throws {
        func copy(ofPageWith clock: VersionVector) throws -> Page {
            let old = page(left, clock: clock)
            let candidates = (100..<200).map { page(stroke($0, x: 105, y: 105), clock: VersionVector(["e": 1])) }
            let winner = try #require(candidates.first { ContentHash.of($0) > ContentHash.of(old) })
            var merge = PageMerge()
            merge.add([old, winner])
            return try #require(merge.pages.values.first { $0.id != first })
        }
        var edited = notebook(1)
        let original = try copy(ofPageWith: VersionVector(["a": 5]))
        edited.pages[original.id] = original
        edited.write(right, on: original.id, by: "b")

        var late = notebook(1)
        let lateCopy = try copy(ofPageWith: VersionVector(["a": 5, "b": 2]))
        #expect(lateCopy.id == original.id)
        late.pages[lateCopy.id] = lateCopy
        #expect(try mergedBothWays(edited, late).0.strokeIDs.contains(StrokeID(value: 11)))
    }
}

@Suite struct MissingCopyTests {
    /// Two devices that wrote in the same place, and their merged notebook.
    private func conflict() throws -> (a: Notebook, b: Notebook, merged: Notebook, copy: PageID) {
        var (a, b) = (notebook(1), notebook(1))
        a.write(left, on: first, by: "a")
        b.write(overlapping, on: first, by: "b")
        let merged = try mergedBothWays(a, b).0
        let copy = try #require(merged.pages.keys.first { $0 != first })
        return (a, b, merged, copy)
    }

    @Test func isMadeAgainFromTheVersionThatLost() throws {
        let (a, b, merged, copy) = try conflict()
        var late = merged
        late.pages[copy] = nil
        let loser = a.strokeIDs == late.strokeIDs ? b : a
        let (restored, notes) = try mergedBothWays(late, loser)
        #expect(restored.pages == merged.pages)
        #expect(restored.pageList.pages == merged.pageList.pages)
        #expect(notes == [.madeAgain(copy)])
    }

    @Test func staysMissingIfNobodyHasThatVersion() throws {
        let (a, b, merged, copy) = try conflict()
        var late = merged
        late.pages[copy] = nil
        let winner = a.strokeIDs == late.strokeIDs ? a : b
        #expect(try mergedBothWays(late, winner).notes == [.missing(copy)])
    }

    @Test func isNotMadeAgainIfItWasDeleted() throws {
        var (a, b, merged, copy) = try conflict()
        merged.deletePage(copy, by: "c", at: time)
        merged.pageList.pages.append(copy)
        let latest = VersionVector(["a": 3, "b": 3])
        merged.pages[first]?.clock = latest
        for (side, device) in [(a, "a"), (b, "b")] as [(Notebook, DeviceID)] {
            var side = side
            side.pages[first]?.clock = VersionVector([device: 3])
            #expect(try mergedBothWays(merged, side).0.pages[copy] == nil)
        }
    }
}

@Suite struct PageListMergeTests {
    @Test func anEditWinsOverADeletion() throws {
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.deletePage(first, by: "a", at: time)
        b.write(left, on: first, by: "b")
        let (merged, notes) = try mergedBothWays(a, b)
        #expect(merged.pages[first] != nil)
        #expect(merged.pageList.pages.contains(first))
        #expect(notes == [.editedAfterDeletion(first)])
    }

    @Test func aRecoveredPageStaysListedBeforeItsNewVersionArrives() throws {
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.deletePage(first, by: "a", at: time)
        b.write(left, on: first, by: "b")
        var recovered = try a.merged(with: b).0
        recovered.pages[first] = page()
        #expect(try mergedBothWays(recovered, a).0.pageList.pages == [first, second])

        recovered.pages[first] = nil
        let (merged, notes) = try mergedBothWays(recovered, a)
        #expect(merged.pageList.pages == [first, second])
        #expect(notes == [.missing(first)])

        recovered.pages[first] = b.pages[first]
        recovered.deletePage(first, by: "a", at: time)
        #expect(try mergedBothWays(recovered, b).0.pageList.pages == [second])
    }

    /// Three devices have settled the same conflict into different page lists, by rules newer than these.
    @Test func resultsOfNewerRulesAreNotExchangedForever() throws {
        var devices = ["cba", "bca", "acb"].map { tags in
            var side = notebook(1)
            side.pageList.clock = VersionVector(["a": 1])
            side.pageList.tags = tags.map(String.init)
            side.pageList.mergeRules = MergeRules.current + 1
            return side
        }
        for _ in 0..<6 {
            let before = devices
            for index in devices.indices {
                for step in [1, 2] {
                    devices[index] = try devices[index].merged(with: before[(index + step) % 3]).0
                }
            }
        }
        #expect(Set(devices).count == 1)
    }

    @Test func twoDeletionsStayDeleted() throws {
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.write(left, on: first, by: "a")
        let old = a
        a.deletePage(first, by: "a", at: time)
        b.deletePage(first, by: "b", at: "2026-12-27T12:00:00Z")
        let merged = try mergedBothWays(mergedBothWays(a, b).0, old).0
        #expect(merged.pages.keys.sorted() == [second])
        #expect(merged.pageList.deletions[first]?.time == "2026-12-27T12:00:00Z")
    }

    @Test func deletingAMissingPageChangesNothing() {
        var a = notebook(1)
        a.deletePage(second, by: "a", at: time)
        #expect(a == notebook(1))
    }

    @Test func deletingAPageAgainRaisesItsMark() throws {
        var a = notebook(1, 2)
        a.write(left, on: first, by: "a")
        let page = try #require(a.pages[first])
        a.deletePage(first, by: "a", at: time)
        a.pages[first] = page
        a.deletePage(first, by: "b", at: time)
        #expect(a.pageList.deletions[first]?.clock == VersionVector(["a": 2, "b": 1]))
    }

    @Test func theNewerPageListWins() throws {
        let a = notebook(1, 2)
        var b = a
        b.editPageList(by: "b") { list in
            list.pages = [second, first]
            list.bookmarks = [PageList.Bookmark(page: second, title: "Start")]
        }
        let (merged, notes) = try mergedBothWays(a, b)
        #expect(merged == b)
        #expect(notes.isEmpty)
    }

    @Test func keepsBookmarksAndTagsOfBothSides() throws {
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.editPageList(by: "a") { list in
            list.tags = ["exam", "math"]
            list.bookmarks = [PageList.Bookmark(page: first, title: "Start")]
        }
        b.editPageList(by: "b") { $0.tags = ["exam", "summer"] }
        let merged = try mergedBothWays(a, b).0.pageList
        #expect(merged.tags.sorted() == ["exam", "math", "summer"])
        #expect(merged.bookmarks.map(\.title) == ["Start"])
        #expect(merged.mergeRules == 1)
    }

    /// Which of the two stays is not important, as long as both devices agree.
    @Test func twoDevicesAgreeOnACover() throws {
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.editPageList(by: "a") { $0.cover = "kyoto-sakura" }
        b.editPageList(by: "b") { $0.cover = "observatory-orion" }
        let cover = try mergedBothWays(a, b).0.pageList.cover
        #expect(["kyoto-sakura", "observatory-orion"].contains(cover))
    }

    @Test func bookmarksOfDeletedPagesDisappear() throws {
        var a = notebook(1, 2)
        a.pageList.bookmarks = [1, 2].map { PageList.Bookmark(page: .numbered($0), title: "") }
        a.deletePage(first, by: "a", at: time)
        #expect(a.pageList.bookmarks.map(\.page) == [second])
    }

    @Test func aMissingPageStaysListed() throws {
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.pages[first] = nil
        b.pages[first] = nil
        let (merged, notes) = try mergedBothWays(a, b)
        #expect(merged.pageList.pages == [first, second])
        #expect(notes == [.missing(first)])
    }

    @Test func aMissingPageThatWasDeletedIsNotListed() throws {
        var (a, b) = (notebook(1, 2), notebook(1, 2))
        a.deletePage(first, by: "a", at: time)
        b.pages[first] = nil
        #expect(try mergedBothWays(a, b).0.pageList.pages == [second])
    }

    @Test func pagesThatAreNotListedAreAdded() throws {
        var a = notebook(1, 2)
        for number in [5, 4] {
            a.pages[.numbered(number)] = page(id: .numbered(number))
        }
        for number in [7, 6] {
            a.pages[.numbered(number)] = page().copy(as: .numbered(number), clock: VersionVector())
        }
        let expected = [1, 7, 6, 2, 4, 5].map(PageID.numbered)
        #expect(try mergedBothWays(a, notebook(1, 2)).0.pageList.pages == expected)
    }

    @Test func differentNotebooksAreNeverMerged() {
        let other = Notebook(pageList: PageList(id: NotebookID(), pages: []), pages: [:])
        #expect(throws: DifferentNotebooksError.self) { try notebook(1).merged(with: other) }
    }
}
