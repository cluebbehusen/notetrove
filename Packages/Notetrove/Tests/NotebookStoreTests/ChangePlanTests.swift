import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookStore

@Suite struct ChangePlanTests {
    private let test: TestFolder

    init() throws {
        test = try TestFolder()
    }

    private func names(_ changes: [FileChange]) -> [String] {
        changes.map { change in
            switch change {
            case .write(let name, _, let old): (old == nil ? "add " : "replace ") + name
            case .addAsset(let name, _): "add " + name
            case .remove(let entry): "remove " + entry.name
            }
        }
    }

    /// Stopping after any of the changes must leave every stroke in some file.
    @Test func newThingsComeFirstAndRemovalsLast() throws {
        let folder = try test.putNotebook(notebook(1, 2, 3))
        try test.put(
            try DocumentFile.write(page(stroke(1, x: 0, y: 0))),
            "shared/pages/\(PageID.numbered(1)) 2.json.gz"
        )
        try test.put([], "shared/pages/.\(PageID.numbered(1)).json.gz.0000000a.tmp", age: 7200)
        var reader = NotebookReader()
        let versions = try reader.readFolder(folder)

        var target = notebook(1, 2, 3)
        target.write(stroke(1, x: 0, y: 0), on: .numbered(1), by: "a")
        target.pages[.numbered(4)] = page(id: .numbered(4))
        target.pageList.pages.insert(.numbered(4), at: 0)
        target.deletePage(.numbered(3), by: "a", at: "2026-12-26T12:00:00Z")
        target.pages[.numbered(2)] = nil
        let asset = try #require(AssetName(String(repeating: "0", count: 64) + ".png"))
        let plan = ChangePlan(from: versions, loaded: [:], to: target, assets: [(asset, test.url)])
        #expect(
            names(plan.changes) == [
                "add assets/\(asset.text)",
                "add pages/\(PageID.numbered(4)).json.gz",
                "replace pages/\(PageID.numbered(1)).json.gz",
                "replace notebook.json",
                "remove pages/\(PageID.numbered(1)) 2.json.gz",
                "remove pages/\(PageID.numbered(3)).json.gz",
                "remove pages/.\(PageID.numbered(1)).json.gz.0000000a.tmp",
            ]
        )
    }

    /// The changed pages in the order in which they are written.
    private func replacements(from before: Notebook, _ change: (inout Notebook) -> Void) throws -> [PageID] {
        let folder = try test.putNotebook(before)
        var reader = NotebookReader()
        let versions = try reader.readFolder(folder)
        let loaded = versions.pages.reduce(into: [FileEntry: Page]()) { loaded, page in
            if let entry = page.value.first?.entry { loaded[entry] = before.pages[page.key] }
        }
        var after = before
        change(&after)
        return ChangePlan(from: versions, loaded: loaded, to: after).changes.compactMap { change in
            guard case .write(let name, _, _) = change, case .page(let id, _) = FileName(name) else { return nil }
            return id
        }
    }

    private let one = stroke(1, x: 0, y: 0)
    private let two = stroke(2, x: 0, y: 50)

    /// The exchange with the library isn't told what has moved where. It sees which page has lost something.
    @Test func pagesThatHaveLostSomethingComeLast() throws {
        var before = notebook(1, 2)
        before.write(one, on: .numbered(1), by: "a")
        let order = try replacements(from: before) { notebook in
            notebook.edit(.numbered(1), by: "a") { $0.strokes = [] }
            notebook.write(one, on: .numbered(2), by: "a")
        }
        #expect(order == [.numbered(2), .numbered(1)])
    }

    /// The stroke goes back to the page on which it counts as erased.
    @Test func aMoveThatIsUndoneAlsoWritesTheDestinationFirst() throws {
        var before = notebook(1, 2)
        before.edit(.numbered(2), by: "a") { $0.erasedStrokes = [StrokeID(value: 1)] }
        before.write(one, on: .numbered(1), by: "a")
        let order = try replacements(from: before) { notebook in
            notebook.edit(.numbered(1), by: "a") {
                $0.strokes = []
                $0.erasedStrokes = [StrokeID(value: 1)]
            }
            notebook.edit(.numbered(2), by: "a") {
                $0.strokes = [one]
                $0.erasedStrokes = []
            }
        }
        #expect(order == [.numbered(2), .numbered(1)])
    }

    /// Something else was erased on the page that gets the stroke, so both have lost something.
    @Test func theDestinationComesFirstEvenIfItHasLostSomethingToo() throws {
        var before = notebook(1, 2, 3)
        before.write(one, on: .numbered(1), by: "a")
        before.write(two, on: .numbered(2), by: "a")
        before.write(stroke(3, x: 0, y: 90), on: .numbered(3), by: "a")
        let order = try replacements(from: before) { notebook in
            notebook.edit(.numbered(1), by: "a") { $0.strokes = [] }
            notebook.edit(.numbered(2), by: "a") { $0.strokes = [one] }
            notebook.edit(.numbered(3), by: "a") { $0.strokes = [two] }
        }
        #expect(order == [.numbered(3), .numbered(2), .numbered(1)])
    }

    /// The stroke has got a new id on its way, so nothing says where it has gone.
    @Test func aPageThatOnlyLosesSomethingComesLast() throws {
        var before = notebook(1, 2)
        before.write(one, on: .numbered(1), by: "a")
        before.write(two, on: .numbered(2), by: "a")
        let order = try replacements(from: before) { notebook in
            notebook.edit(.numbered(1), by: "a") { $0.strokes = [] }
            notebook.edit(.numbered(2), by: "a") { $0.strokes = [stroke(9, x: 0, y: 0)] }
        }
        #expect(order == [.numbered(2), .numbered(1)])
    }

    /// Neither can be first without a gap, and both have to be written.
    @Test func pagesThatHaveExchangedStrokesAreBothWritten() throws {
        var before = notebook(1, 2)
        before.write(one, on: .numbered(1), by: "a")
        before.write(two, on: .numbered(2), by: "a")
        let order = try replacements(from: before) { notebook in
            notebook.edit(.numbered(1), by: "a") { $0.strokes = [two] }
            notebook.edit(.numbered(2), by: "a") { $0.strokes = [one] }
        }
        #expect(Set(order) == [.numbered(1), .numbered(2)])
    }

    /// The first page has got another shape, so the number of its items says nothing.
    @Test func aPageThatHasGotAShapeComesFirst() throws {
        func box(_ number: Int) -> JSONValue {
            [
                "type": "shape", "id": .string(ItemID.numbered(number).description), "kind": "ellipse",
                "frame": [0, 0, 9, 9],
            ]
        }
        var before = notebook(1, 2)
        before.edit(.numbered(1), by: "a") { $0.items.append(box(1)) }
        before.write(one, on: .numbered(2), by: "a")
        let order = try replacements(from: before) { notebook in
            notebook.edit(.numbered(1), by: "a") { $0.items = $0.items.dropLast() + [box(2)] }
            notebook.edit(.numbered(2), by: "a") { page in
                page.strokes = []
                page.items.append(box(1))
            }
        }
        #expect(order == [.numbered(2), .numbered(1)])
    }

    @Test func plainNotebooksStayPlain() throws {
        var plain = notebook(1)
        plain.pageList = try plain.pageList.storingPagesPlain(by: "a")
        try test.put(try DocumentFile.write(plain.pageList), "shared/notebook.json")
        try test.put(try DocumentFile.write(page()), "shared/pages/\(PageID.numbered(1)).json.gz")
        var reader = NotebookReader()
        let versions = try reader.readFolder(PackageFolder(test.url.appending(path: "shared")))
        #expect(
            names(ChangePlan(from: versions, loaded: [:], to: plain).changes) == [
                "add pages/\(PageID.numbered(1)).json", "remove pages/\(PageID.numbered(1)).json.gz",
            ]
        )
    }
}

@Suite struct FileNameTests {
    @Test(arguments: [
        ("notebook.json", FileName.pageList),
        ("notebook 2.json", .otherPageList),
        ("notebook.txt", .unknown),
        (".notebook.json.0a1b2c3d.tmp", .leftoverPageList),
        (".notebook.json.tmp", .unknown),
        (".journal.json.0a1b2c3d.tmp", .unknown),
        ("pages/aaaaaaaa-0000-4000-8000-000000000001.json", .page(.numbered(1), isCompressed: false)),
        ("pages/aaaaaaaa-0000-4000-8000-000000000001.json.gz", .page(.numbered(1), isCompressed: true)),
        ("pages/aaaaaaaa-0000-4000-8000-000000000001 2.json.gz", .otherPage),
        ("pages/.aaaaaaaa-0000-4000-8000-000000000001.json.gz.0a1b2c3d.tmp", .leftoverPage),
        ("pages/.other.json.gz.0a1b2c3d.tmp", .leftoverPage),
        ("pages/.other.png.0a1b2c3d.tmp", .unknown),
        (".notebook 2.json.0a1b2c3d.tmp", .leftoverPageList),
        ("pages/.DS_Store", .unknown),
        ("pages/draft.txt", .unknown),
        ("assets/a.png", .unknown),
    ])
    func saysWhatAFileIs(name: String, expected: FileName) {
        #expect(FileName(name) == expected)
    }
}
