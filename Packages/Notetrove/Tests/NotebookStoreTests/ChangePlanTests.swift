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

    /// The exchange with the library doesn't know what has moved where. It only sees which page has lost something.
    @Test func pagesThatHaveLostSomethingComeLast() throws {
        var before = notebook(1, 2)
        before.write(stroke(1, x: 0, y: 0), on: .numbered(1), by: "a")
        let folder = try test.putNotebook(before)
        var reader = NotebookReader()
        let versions = try reader.readFolder(folder)
        let loaded = Dictionary(
            uniqueKeysWithValues: versions.pages.compactMap { id, versions in
                versions.first.flatMap { version in before.pages[id].map { (version.entry, $0) } }
            }
        )
        var after = before
        after.edit(.numbered(1), by: "a") { $0.strokes = [] }
        after.write(stroke(1, x: 0, y: 0), on: .numbered(2), by: "a")
        #expect(
            names(ChangePlan(from: versions, loaded: loaded, to: after).changes) == [
                "replace pages/\(PageID.numbered(2)).json.gz", "replace pages/\(PageID.numbered(1)).json.gz",
            ]
        )
    }

    /// The stroke goes back to the page on which it counts as erased.
    @Test func aMoveThatIsUndoneAlsoWritesTheDestinationFirst() throws {
        var before = notebook(1, 2)
        before.edit(.numbered(2), by: "a") { $0.erasedStrokes = [StrokeID(value: 1)] }
        before.write(stroke(1, x: 0, y: 0), on: .numbered(1), by: "a")
        let folder = try test.putNotebook(before)
        var reader = NotebookReader()
        let versions = try reader.readFolder(folder)
        let loaded = Dictionary(
            uniqueKeysWithValues: versions.pages.compactMap { id, versions in
                versions.first.flatMap { version in before.pages[id].map { (version.entry, $0) } }
            }
        )
        var after = before
        after.edit(.numbered(1), by: "a") {
            $0.strokes = []
            $0.erasedStrokes = [StrokeID(value: 1)]
        }
        after.edit(.numbered(2), by: "a") {
            $0.strokes = [stroke(1, x: 0, y: 0)]
            $0.erasedStrokes = []
        }
        #expect(
            names(ChangePlan(from: versions, loaded: loaded, to: after).changes) == [
                "replace pages/\(PageID.numbered(2)).json.gz", "replace pages/\(PageID.numbered(1)).json.gz",
            ]
        )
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
