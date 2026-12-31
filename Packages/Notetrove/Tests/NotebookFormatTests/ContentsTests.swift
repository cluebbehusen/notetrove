import Foundation
import TestSupport
import Testing

@testable import NotebookFormat

private let asset = String(repeating: "0a", count: 32) + ".pdf"

private func item(_ number: Int, _ fields: JSONObject) -> JSONValue {
    var item: JSONObject = ["id": .string("eeeeeeee-0000-4000-8000-00000000000\(number)")]
    for key in fields.keys {
        item[key] = fields[key]
    }
    return .object(item)
}

/// A connector with everything it needs, and some changes.
func connector(_ changes: JSONObject) -> JSONObject {
    var fields: JSONObject = [
        "type": "connector", "from": ["point": [10, 20]], "to": ["point": [30, 40]], "path": "M10 20 L30 40",
        "stroke": ["color": "#112233FF", "width": 2],
    ]
    for key in changes.keys {
        fields[key] = changes[key] == .null ? nil : changes[key]
    }
    return fields
}

private func contents(_ items: JSONValue...) -> PageContents {
    Page(id: .numbered(1), width: 600, height: 800, items: items).contents
}

@Suite struct PageContentsTests {
    @Test(arguments: FormatFolder.examples)
    func examplesAreNotDamaged(example: String) throws {
        let folder = "examples/\(example).notetrove"
        let list = try DocumentFile.readPageList(FormatFolder.bytes("\(folder)/notebook.json"))
        for id in list.pages {
            let page = try DocumentFile.readPage(FormatFolder.bytes("\(folder)/pages/\(id).json.gz"))
            #expect(page.contents.damage.isEmpty)
            #expect(page.contents.items.count == page.items.count)
        }
    }

    @Test func readsLayersAndGroups() {
        let layer = item(
            1,
            ["type": "ink", "role": "highlight", "blend": "multiply", "strokes": [stroke(1, x: 0, y: 0)]]
        )
        let unknown = item(2, ["type": "hologram", "frame": [1, 2, 3, 4]])
        let group = item(3, ["type": "group", "items": [layer, unknown]])
        let page = contents(item(4, ["type": "ink", "strokes": []]), group)
        #expect(page.width == 600)
        #expect(page.height == 800)
        #expect(page.damage.isEmpty)
        guard case .ink(let notes) = page.items[0], case .group(let group) = page.items[1],
            case .ink(let highlights) = group.items[0]
        else {
            Issue.record("wrong items")
            return
        }
        #expect(!notes.isForHighlights)
        #expect(!notes.isMultiplied)
        #expect(highlights.isForHighlights)
        #expect(highlights.isMultiplied)
        #expect(highlights.strokes.map(\.id) == [StrokeID(value: 1)])
        #expect(group.items[1] == .other(.numbered(2), frame: PageRect(x: 1, y: 2, width: 3, height: 4)))
    }

    @Test func aLockedLayerStaysLocked() throws {
        let id = "aaaaaaaa-0000-4000-8000-0000000000"
        let page = Page(
            id: .numbered(1),
            width: 600,
            height: 800,
            items: [
                ["type": "ink", "id": .string(id + "01"), "locked": true, "strokes": []],
                ["type": "ink", "id": .string(id + "02"), "strokes": []],
            ]
        )
        let layers = page.contents.items.compactMap { if case .ink(let layer) = $0 { layer } else { nil } }
        #expect(layers.map(\.isLocked) == [true, false])
        let changed = page.contents.replacingStrokes(of: layers[0], with: [])
        #expect(changed == page.contents)
    }

    @Test func strokesCanBeReplacedInBothForms() throws {
        let (one, two) = (stroke(1, x: 0, y: 0), stroke(2, x: 0, y: 0))
        let other = item(1, ["type": "ink", "strokes": [stroke(3, x: 0, y: 0)]])
        let unknown = item(2, ["type": "hologram"])
        var page = Page(
            id: .numbered(1),
            width: 600,
            height: 800,
            items: [other, item(3, ["type": "ink", "strokes": [one]]), unknown]
        )
        guard case .ink(let layer) = page.contents.items[1] else {
            Issue.record("wrong items")
            return
        }
        let contents = page.contents.replacingStrokes(of: layer, with: [try Stroke(two)])
        page.replaceStrokes(inLayer: 1, with: [try Stroke(two)], removed: [StrokeID(value: 1)])
        #expect(page.contents == contents)
        #expect(page.erasedStrokes == [StrokeID(value: 1)])

        page.replaceStrokes(inLayer: 1, with: [try Stroke(one), try Stroke(two)], removed: [])
        #expect(page.erasedStrokes.isEmpty)
        #expect(page.strokeIDs == [3, 1, 2].map { StrokeID(value: $0) })

        let before = page
        page.replaceStrokes(inLayer: 7, with: [], removed: [])
        #expect(page == before)
    }

    @Test func onlyTheDamagedStrokeIsLeftOut() {
        let good = stroke(1, x: 0, y: 0)
        let bad = stroke(2, x: 0, y: 0, changes: ["n": 3])
        let page = contents(item(1, ["type": "ink", "strokes": [good, bad, good, ["n": 1]]]))
        guard case .ink(let layer) = page.items[0] else {
            Issue.record("wrong items")
            return
        }
        #expect(layer.strokes.map(\.id) == [StrokeID(value: 1)])
        #expect(
            page.damage == [
                DamageError(place: "stroke 00000002", field: "x"), DamageError(place: "stroke 00000001", field: "id"),
                DamageError(place: "stroke", field: "id"),
            ]
        )
    }

    @Test(
        arguments: [
            ("paragraphs", ["type": "text", "frame": [0, 0, 1, 1]]),
            ("frame", ["type": "text", "paragraphs": []]),
            ("asset", ["type": "image", "frame": [0, 0, 1, 1], "asset": "../../secret.png"]),
            ("kind", ["type": "shape", "frame": [0, 0, 1, 1]]),
            ("frame", ["type": "shape", "kind": "ellipse", "frame": [0, 0, 1, 2_000_000]]),
            ("strokes", ["type": "ink", "strokes": nil]),
            ("items", ["type": "group"]),
        ] as [(String, JSONObject)]
    )
    func reportsWhatIsWrongWithAnItem(field: String, fields: JSONObject) {
        let page = contents(item(1, fields))
        #expect(page.items.isEmpty)
        #expect(page.damage.map(\.field) == [field])
    }

    @Test func everyItemHasAnID() {
        let page = contents(
            item(1, ["type": "ink", "strokes": []]),
            item(2, ["type": "shape", "kind": "ellipse", "frame": [0, 0, 1, 1]]),
            item(3, connector([:])),
            item(4, ["type": "group", "items": []]),
            item(5, ["type": "future"])
        )
        #expect(page.items.map(\.id) == (1...5).map(ItemID.numbered))
    }

    @Test func itemsNeedTheirOwnID() {
        let one = item(1, ["type": "future"])
        let page = contents(one, one, 7, ["type": "future", "id": "1"], item(2, [:]))
        #expect(page.items == [.other(.numbered(1), frame: nil)])
        #expect(page.damage.count == 4)
    }

    @Test func groupsCanBeSixteenLevelsDeep() {
        func nested(_ depth: Int) -> JSONValue {
            let id = "eeeeeeee-0000-4000-8000-0000000000" + (depth < 10 ? "0" : "") + String(depth)
            return ["type": "group", "id": .string(id), "items": depth == 1 ? [] : JSONValue([nested(depth - 1)])]
        }
        #expect(contents(nested(16)).damage.isEmpty)
        #expect(contents(nested(17)).damage.map(\.field) == ["items"])
    }

    @Test func aDamagedListOfErasedStrokesIsReported() throws {
        var fields = page().fields
        fields["erased"] = true
        #expect(try Page(.object(fields)).contents.damage == [DamageError(place: "page", field: "erased")])
    }
}

@Suite struct BackgroundTests {
    private func read(_ background: JSONValue) throws -> PageContents {
        var fields = Page(id: .numbered(1), width: 600, height: 800, items: []).fields
        fields["background"] = background
        return try Page(.object(fields)).contents
    }

    @Test func missingFieldsHaveDefaults() throws {
        #expect(contents().background == Background())
        let dots = try read(["pattern": ["type": "dots"]]).background.pattern
        #expect(dots == Background.Pattern(kind: .dots))
        #expect(dots.width == 1.4)
        #expect(try read(["pattern": ["type": "hexagons"]]).background.pattern.kind == .blank)
        #expect(try read(["asset": ["file": .string(asset)]]).background.asset?.page == 1)
    }

    @Test func survivesWritingAndReading() throws {
        let file = try #require(AssetName(asset))
        let backgrounds = [
            Background(),
            Background(color: .black, pattern: Background.Pattern(kind: .ruled, spacing: 30, margin: 72)),
            Background(
                pattern: Background.Pattern(kind: .grid, origin: PagePoint(x: 1, y: 2.5), color: .black, width: 1)
            ),
            Background(asset: Background.Asset(file: file)),
            Background(asset: Background.Asset(file: file, page: 3, rect: PageRect(x: 1, y: 2, width: 3, height: 4))),
        ]
        for background in backgrounds {
            let page = Page(id: .numbered(1), width: 600, height: 800, background: background, items: [])
            #expect(page.contents.background == background)
            #expect(page.contents.damage.isEmpty)
        }
    }

    @Test(
        arguments: [
            ("", 7),
            ("color", ["color": "red"]),
            ("", ["pattern": 1]),
            ("spacing", ["pattern": ["spacing": 0.5]]),
            ("origin", ["pattern": ["origin": [1]]]),
            ("width", ["pattern": ["width": -1]]),
            ("margin", ["pattern": ["margin": "wide"]]),
            ("marginColor", ["pattern": ["marginColor": 1]]),
            ("file", ["asset": ["file": "a.pdf"]]),
            ("page", ["asset": ["file": .string(asset), "page": 0]]),
            ("rect", ["asset": ["file": .string(asset), "rect": [1, 2]]]),
        ] as [(String, JSONValue)]
    )
    func reportsWhatIsWrong(field: String, background: JSONValue) throws {
        let contents = try read(background)
        #expect(contents.background == Background())
        #expect(contents.damage.map(\.field) == [field])
    }

    @Test(arguments: [
        "", "a.pdf", "../" + asset, asset.uppercased(), asset + ".exe", String(asset.dropLast(4)),
        asset.dropLast(3) + "",
        asset + "abcdefgh",
    ])
    func rejectsOtherAssetNames(name: String) {
        #expect(AssetName(name) == nil)
    }

    @Test func readsColors() {
        #expect(PageColor("#1C2230FF")?.rgba == 0x1C22_30FF)
        #expect(PageColor("#0000000F")?.text == "#0000000F")
        for text in ["", "#", "1C2230FF", "#1c2230ff", "#1C2230", "#+C2230FF", "red"] {
            #expect(PageColor(text) == nil)
        }
    }
}
