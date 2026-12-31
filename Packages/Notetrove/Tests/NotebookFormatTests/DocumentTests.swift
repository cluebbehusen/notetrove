import Foundation
import TestSupport
import Testing

@testable import NotebookFormat

private let pageJSON: JSONValue = [
    "format": "notetrove-page", "version": "0.1", "id": "aaaaaaaa-0000-4000-8000-000000000001",
    "clock": ["aaaaaaaa": 3], "size": [600, 800], "items": [],
]

private let pageListJSON: JSONValue = [
    "format": "notetrove", "version": "0.1", "id": "cccccccc-0000-4000-8000-000000000001",
    "clock": ["aaaaaaaa": 1], "pages": ["aaaaaaaa-0000-4000-8000-000000000001"],
]

/// Every invalid header, with the error it has to give. They apply to pages and page lists alike.
private let invalidHeaders: [([String: JSONValue], DocumentError)] = [
    (["format": "something"], .wrongKind),
    (["format": nil], .wrongKind),
    (["version": "9.0"], .newerVersion("9.0")),
    (["version": "0"], .invalidField("version")),
    (["version": "0."], .invalidField("version")),
    (["version": "0.x"], .invalidField("version")),
    (["version": "99999999999999999999.0"], .invalidField("version")),
    (["version": 1], .invalidField("version")),
    (["clock": ["aaaaaaaa": -1]], .invalidField("clock")),
    (["id": "1"], .invalidField("id")),
    (["id": 1], .invalidField("id")),
]

private func changed(_ json: JSONValue, _ changes: [String: JSONValue]) -> JSONValue {
    var object = json.object ?? [:]
    for (key, value) in changes {
        object[key] = value == .null ? nil : value
    }
    return .object(object)
}

@Suite struct PageTests {
    @Test func readsAPage() throws {
        let page = try Page(pageJSON)
        #expect(page.id == .numbered(1))
        #expect(page.clock["a"] == 3)
        #expect(page.width == 600)
        #expect(page.height == 800)
        #expect(page.items.isEmpty)
        #expect(page.conflictOf == nil)
        #expect(page.mergeRules == 0)
        #expect(page.erasedStrokes.isEmpty)
    }

    @Test(
        arguments: invalidHeaders + [
            (["size": nil], .invalidField("size")), (["size": [600]], .invalidField("size")),
            (["size": [600, 0]], .invalidField("size")), (["size": ["a", 1]], .invalidField("size")),
            (["size": [600, 20_001]], .invalidField("size")),
            (["size": nil, "canvas": "yes"], .invalidField("size")),
            (["items": "none"], .invalidField("items")), (["items": nil], .invalidField("items")),
        ]
    )
    func rejectsAnInvalidPage(changes: [String: JSONValue], error: DocumentError) {
        #expect(throws: error) { try Page(changed(pageJSON, changes)) }
    }

    @Test func aCanvasHasNoSize() throws {
        let canvas = Page(canvas: .numbered(1), items: [["type": "ink"]])
        #expect(canvas.isCanvas && canvas.width == 0 && canvas.height == 0)
        #expect(canvas.fields["size"] == nil && canvas.contents.isCanvas)
        #expect(try Page(.object(canvas.fields)) == canvas)
        #expect(try Page(changed(pageJSON, ["size": nil, "canvas": true])).isCanvas)
        #expect(try !Page(pageJSON).isCanvas && !Page(pageJSON).contents.isCanvas)
        #expect(canvas.copy(as: .numbered(2), clock: VersionVector()).isCanvas)
    }

    /// Only its color counts, also if other software has left something else there.
    @Test func aCanvasHasNothingButAColor() throws {
        let background: JSONValue = ["color": "#112233FF", "pattern": ["kind": "dots", "spacing": 0], "asset": 1]
        let changes = ["canvas": true, "background": background]
        let contents = try Page(changed(pageJSON, changes)).contents
        #expect(contents.isCanvas && contents.width == 0 && contents.damage.isEmpty)
        #expect(contents.background == Background(color: PageColor(rgba: 0x1122_33FF)))
        #expect(try Page(changed(pageJSON, ["canvas": true, "background": [:]])).contents.background == Background())
        #expect(try !Page(changed(pageJSON, ["background": background])).contents.damage.isEmpty)
    }

    @Test func rejectsSomethingElse() {
        #expect(throws: DocumentError.wrongKind) { try Page([]) }
        #expect(throws: DocumentError.wrongKind) { try Page(pageListJSON) }
    }

    @Test func createsAPage() throws {
        let page = Page(id: .numbered(1), width: 600, height: 800, items: [["type": "ink"]])
        #expect(page.clock == VersionVector())
        #expect(try Page(.object(page.fields)) == page)
    }

    @Test func changesKeepUnknownFields() throws {
        var page = try Page(changed(pageJSON, ["future": 1]))
        page.clock = page.clock.advanced(by: "b")
        page.items = [["type": "text"]]
        page.mergeRules = 1
        page.erasedStrokes = [StrokeID(value: 2), StrokeID(value: 1)]
        #expect(page.fields["future"] == 1)
        #expect(page.fields["clock"] == ["aaaaaaaa": 3, "bbbbbbbb": 1])
        #expect(page.fields["merged"] == 1)
        #expect(page.fields["erased"] == ["00000001", "00000002"])
        #expect(page.erasedStrokes.count == 2)
        #expect(try Page(.object(page.fields)) == page)
    }

    @Test func removesFieldsThatHaveTheirDefault() throws {
        var page = try Page(changed(pageJSON, ["merged": 1, "erased": ["00000001"]]))
        page.mergeRules = 0
        page.erasedStrokes = []
        #expect(try page == Page(pageJSON))
    }

    @Test func aCopyRefersToTheOriginal() throws {
        let copy = try Page(pageJSON).copy(as: .numbered(2), clock: VersionVector(["b": 1]))
        #expect(copy.id == .numbered(2))
        #expect(copy.conflictOf == .numbered(1))
        #expect(try Page(.object(copy.fields)) == copy)
    }
}

@Suite struct PageListTests {
    @Test func readsAPageList() throws {
        let list = try PageList(pageListJSON)
        #expect(list.id.description == "cccccccc-0000-4000-8000-000000000001")
        #expect(list.pages == [.numbered(1)])
        #expect(list.deletions.isEmpty)
        #expect(list.bookmarks.isEmpty)
        #expect(list.tags.isEmpty)
        #expect(list.mergeRules == 0)
        #expect(!list.isAlwaysLight)
    }

    @Test(
        arguments: invalidHeaders + [
            (["pages": nil], .invalidField("pages")),
            (["pages": [1]], .invalidField("pages")),
            (["pages": ["1"]], .invalidField("pages")),
            (
                ["pages": ["aaaaaaaa-0000-4000-8000-000000000001", "aaaaaaaa-0000-4000-8000-000000000001"]],
                .invalidField("pages")
            ),
            (["deletedPages": []], .invalidField("deletedPages")),
            (["deletedPages": ["1": ["clock": [:]]]], .invalidField("deletedPages")),
            (["deletedPages": ["aaaaaaaa-0000-4000-8000-000000000001": 1]], .invalidField("deletedPages")),
            (["deletedPages": ["aaaaaaaa-0000-4000-8000-000000000001": [:]]], .invalidField("deletedPages")),
        ]
    )
    func rejectsAnInvalidPageList(changes: [String: JSONValue], error: DocumentError) {
        #expect(throws: error) { try PageList(changed(pageListJSON, changes)) }
    }

    @Test func createsAPageList() throws {
        let list = PageList(id: NotebookID(), pages: [.numbered(1), .numbered(2)])
        #expect(try PageList(.object(list.fields)) == list)
    }

    @Test func bookmarksGoWithTheirPage() throws {
        let start = ["page": .string(PageID.numbered(1).description), "title": "Start"] as JSONValue
        var list = try PageList(changed(pageListJSON, ["bookmarks": [start, ["title": "Nowhere"]]]))
        list.pages = [.numbered(1), .numbered(2)]
        list.removeBookmarksOfUnlistedPages()
        #expect(list.fields["bookmarks"] == [start])
        list.pages = [.numbered(2)]
        list.removeBookmarksOfUnlistedPages()
        #expect(list.fields["bookmarks"] == [])
    }

    @Test func changesKeepUnknownFields() throws {
        var list = try PageList(changed(pageListJSON, ["future": 1]))
        list.clock = list.clock.advanced(by: "b")
        list.pages = [.numbered(2), .numbered(1)]
        list.deletions[.numbered(4)] = PageList.Deletion(clock: VersionVector(["b": 2]), time: "2026-12-26T12:00:00Z")
        list.deletions[.numbered(3)] = PageList.Deletion(clock: VersionVector(["a": 2]), time: "")
        list.bookmarks = [PageList.Bookmark(page: .numbered(1), title: "Start")]
        list.tags = ["exam"]
        list.isAlwaysLight = true
        list.cover = "com.example.waves"
        list.mergeRules = 1
        #expect(list.fields["future"] == 1)
        #expect(
            list.fields["deletedPages"]?.object?.keys == [
                PageID.numbered(3).description, PageID.numbered(4).description,
            ]
        )
        #expect(list.bookmarks.map(\.title) == ["Start"])
        #expect(list.tags == ["exam"])
        #expect(list.isAlwaysLight)
        #expect(list.fields["paper"] == "light")
        #expect(list.cover == "com.example.waves")
        #expect(list.fields["cover"] == "com.example.waves")
        #expect(try PageList(.object(list.fields)) == list)
    }

    @Test func removesFieldsThatAreEmpty() throws {
        var list = try PageList(
            changed(
                pageListJSON,
                ["merged": 1, "tags": ["a"], "paper": "light", "cover": "a", "bookmarks": [["page": "1"], 1]]
            )
        )
        #expect(list.bookmarks.isEmpty)
        list.mergeRules = 0
        list.tags = []
        list.isAlwaysLight = false
        list.cover = nil
        list.bookmarks = []
        #expect(try list == PageList(pageListJSON))
    }

    @Test func aDeletionWithoutATimeIsKept() throws {
        let marks: JSONValue = ["aaaaaaaa-0000-4000-8000-000000000001": ["clock": ["aaaaaaaa": 1]]]
        let list = try PageList(changed(pageListJSON, ["deletedPages": marks]))
        #expect(list.deletions[.numbered(1)]?.clock == VersionVector(["a": 1]))
        #expect(list.deletions[.numbered(1)]?.time == nil)
    }

    @Test func changingABookmarkKeepsItsUnknownFields() throws {
        let bookmark: JSONValue = ["page": "aaaaaaaa-0000-4000-8000-000000000001", "title": "a", "future": 1]
        var list = try PageList(changed(pageListJSON, ["bookmarks": JSONValue([bookmark])]))
        list.bookmarks[0].title = "b"
        list.bookmarks.append(PageList.Bookmark(page: .numbered(1), title: "c"))
        #expect(list.fields["bookmarks"]?.elements?.first?.object?["future"] == 1)
        #expect(list.bookmarks.map(\.title) == ["b", "c"])
    }

    /// Two devices can recognize the same duplicate before either has said so.
    @Test func aDuplicateGetsTheSameIDEverywhere() throws {
        let list = try PageList(changed(pageListJSON, ["future": 1]))
        let ids = ["a", "a", "b"].map { list.id.forDuplicate(named: $0) }
        #expect(ids[0] == ids[1])
        #expect(ids[0] != ids[2])
        let duplicate = list.duplicated(as: ids[0], by: "b")
        #expect(duplicate.id == ids[0])
        #expect(duplicate.pages == list.pages)
        #expect(duplicate.clock == VersionVector(["a": 1, "b": 1]))
        #expect(duplicate.fields["future"] == 1)
        #expect(try PageList(.object(duplicate.fields)) == duplicate)
    }

    @Test func saysWhetherPageFilesAreCompressed() throws {
        #expect(try PageList(pageListJSON).storesPagesCompressed)
        #expect(try PageList(changed(pageListJSON, ["pageFiles": "gzip"])).storesPagesCompressed)
        #expect(try !PageList(changed(pageListJSON, ["pageFiles": "plain"])).storesPagesCompressed)
    }

    @Test func aBookmarkWithoutATitleIsKept() throws {
        let bookmark: JSONValue = ["page": "aaaaaaaa-0000-4000-8000-000000000001"]
        let list = try PageList(changed(pageListJSON, ["bookmarks": JSONValue([bookmark])]))
        #expect(list.bookmarks.map(\.title) == [""])
        #expect(list.bookmarks.map(\.page) == [.numbered(1)])
    }
}

@Suite struct DocumentFileTests {
    private func pagePaths(of example: String) throws -> [String] {
        let folder = "examples/\(example).notetrove/pages"
        let names = try FileManager.default.contentsOfDirectory(atPath: FormatFolder.url.appending(path: folder).path)
        return names.filter { $0.hasSuffix(".json.gz") }.map { "\(folder)/\($0)" }
    }

    @Test(arguments: FormatFolder.examples)
    func rewritingAnExampleChangesNothing(example: String) throws {
        let list = try FormatFolder.bytes("examples/\(example).notetrove/notebook.json")
        #expect(try DocumentFile.write(try DocumentFile.readPageList(list)) == list)
        let paths = try pagePaths(of: example)
        #expect(!paths.isEmpty)
        for path in paths {
            let bytes = try FormatFolder.bytes(path)
            let text = try Gzip.decompress(bytes, limit: DocumentFile.largestSize)
            let page = try DocumentFile.readPage(bytes)
            #expect(try DocumentFile.write(page, compressed: false) == text)
            #expect(try DocumentFile.readPage(try DocumentFile.write(page)) == page)
        }
    }

    @Test func writesGroupsAndStrokesOnLinesOfTheirOwn() throws {
        let group: JSONValue = [
            "type": "group", "items": [["type": "ink", "strokes": [["n": 1], ["n": 2]]], ["type": "text"]],
        ]
        let page = try Page(
            changed(pageJSON, ["items": JSONValue([group, ["type": "ink", "strokes": 1], ["strokes": []], 7])])
        )
        let text = String(decoding: try DocumentFile.write(page, compressed: false), as: UTF8.self)
        let expected = """
             "items":[
              {"type":"group","items":[
               {"type":"ink","strokes":[
                {"n":1},
                {"n":2}
               ]},
               {"type":"text"}
              ]},
              {"type":"ink","strokes":1},
              {"strokes":[]},
              7
             ]
            }

            """
        #expect(text.hasSuffix(expected))
    }

    @Test func anEmptyFileIsNotABlankPage() {
        #expect(throws: DocumentError.empty) { try DocumentFile.readPage([]) }
        #expect(throws: DocumentError.empty) { try DocumentFile.readPageList([]) }
    }

    @Test func rejectsDamagedFiles() throws {
        let bytes = try DocumentFile.write(try Page(pageJSON))
        var wrongChecksum = bytes
        wrongChecksum[bytes.count - 8] ^= 1
        #expect(throws: DocumentError.damagedArchive) { try DocumentFile.readPage(bytes.dropLast(20).map { $0 }) }
        #expect(throws: DocumentError.damagedArchive) { try DocumentFile.readPage([0x1F, 0x8B]) }
        #expect(throws: DocumentError.damagedArchive) { try DocumentFile.readPage(wrongChecksum) }
        #expect(throws: DocumentError.damagedArchive) { try DocumentFile.readPage(bytes + bytes) }
        #expect(throws: DocumentError.invalidJSON(JSONError(reason: .unexpectedEnd, offset: 1))) {
            try DocumentFile.readPage([UInt8(ascii: "{")])
        }
    }

    @Test func onlyWritesWhatCanBeReadAgain() throws {
        let long = String(repeating: "a", count: DocumentFile.largestSize)
        let tooLarge = Page(id: .numbered(1), width: 600, height: 800, items: [["type": .string(long)]])
        #expect(throws: DocumentError.tooLarge) { try DocumentFile.write(tooLarge) }

        let infinite = Page(id: .numbered(1), width: .infinity, height: 800, items: [])
        #expect(throws: DocumentError.self) { try DocumentFile.write(infinite) }

        let rounded = Page(id: .numbered(1), width: 600, height: 800, items: [["n": .integers([1 << 53 + 1])]])
        #expect(throws: DocumentError.notWritable) { try DocumentFile.write(rounded) }

        let twice = PageList(id: NotebookID(), pages: [.numbered(1), .numbered(1)])
        #expect(throws: DocumentError.invalidField("pages")) { try DocumentFile.write(twice) }
    }

    @Test func rejectsFilesThatAreTooLarge() {
        let spaces = [UInt8](repeating: UInt8(ascii: " "), count: DocumentFile.largestSize + 1)
        #expect(throws: DocumentError.tooLarge) { try DocumentFile.readPage(spaces) }
        #expect(throws: DocumentError.tooLarge) { try DocumentFile.readPage(Gzip.compress(spaces)) }
    }

    @Test func equalPagesGiveEqualFiles() throws {
        let bytes = try DocumentFile.write(try Page(pageJSON))
        #expect(try bytes == DocumentFile.write(Page(pageJSON)))
        #expect(bytes[9] == 255)
    }
}
