import TestSupport
import Testing

@testable import NotebookFormat

private let outline: JSONValue = ["color": "#112233FF", "width": 1.5]

private func makeShape(_ changes: JSONObject = [:]) throws -> PageShape {
    var fields: JSONObject = ["type": "shape", "kind": "rectangle", "frame": [10, 20, 100, 50]]
    for key in changes.keys {
        fields[key] = changes[key] == .null ? nil : changes[key]
    }
    return try #require(try PageShape(fields, id: .numbered(1)))
}

private func label(_ changes: JSONObject = [:]) -> JSONValue {
    var fields: JSONObject = [
        "paragraphs": [["runs": [["text": "Web "], ["text": "client", "bold": true]]]],
        "lines": [["p": 0, "from": 0, "to": 10, "x": 20, "baseline": 50, "width": 60]],
    ]
    for key in changes.keys {
        fields[key] = changes[key] == .null ? nil : changes[key]
    }
    return .object(fields)
}

@Suite struct PageShapeTests {
    @Test func readsAllFields() throws {
        let shape = try makeShape([
            "radius": 8, "rotation": -15, "stroke": ["color": "#112233FF", "width": 2, "dash": "dotted"],
            "fill": ["color": "#EAF1FBFF"], "locked": true, "text": label(),
        ])
        #expect(shape.kind == .rectangle(radius: 8))
        #expect(shape.frame == PageRect(x: 10, y: 20, width: 100, height: 50))
        #expect(shape.rotation == -15)
        #expect(shape.stroke == LineStyle(color: PageColor(rgba: 0x1122_33FF), width: 2, dash: .dotted))
        #expect(shape.fill == PageColor(rgba: 0xEAF1_FBFF))
        #expect(shape.isLocked)
        #expect(shape.label?.plainText == "Web client")
        let plain = try makeShape()
        #expect(plain.kind == .rectangle(radius: 0) && plain.rotation == 0)
        #expect(plain.stroke == nil && plain.fill == nil && plain.label == nil && !plain.isLocked)
    }

    @Test func knowsEveryKind() throws {
        let points: JSONValue = [[0, 0], [1, 0.5]]
        let corners = [PagePoint(x: 0, y: 0), PagePoint(x: 1, y: 0.5)]
        let kinds: [(String, PageShape.Kind)] = [
            ("ellipse", .ellipse), ("triangle", .triangle), ("diamond", .diamond), ("polygon", .polygon(corners)),
            ("polyline", .polyline(corners)),
        ]
        for (name, kind) in kinds {
            #expect(try makeShape(["kind": .string(name), "points": points]).kind == kind)
        }
        #expect(
            try makeShape(["stroke": ["color": "#112233FF", "width": 1, "dash": "wavy"]]).stroke?.dash
                == .solid
        )
    }

    @Test(
        arguments: [
            ("frame", ["frame": [0, 0, 1]]), ("frame", ["frame": [0, 0, -1, 1]]), ("frame", ["frame": [0, 0, 1, -1]]),
            ("kind", ["kind": nil]), ("radius", ["radius": -1]),
            ("rotation", ["rotation": "left"]), ("stroke", ["stroke": ["color": "#112233FF"]]),
            ("stroke", ["stroke": ["color": "red", "width": 1]]),
            ("stroke", ["stroke": ["color": "#112233FF", "width": -1]]),
            ("stroke", ["stroke": 1]), ("fill", ["fill": [:]]), ("text", ["text": 1]),
            ("points", ["kind": "polygon"]), ("points", ["kind": "polyline", "points": [[0, 0]]]),
            ("points", ["kind": "polyline", "points": [[0, 0], [1]]]),
            ("points", ["kind": "polygon", "points": [[0, 0], [2, 1]]]),
            ("points", ["kind": "polygon", "points": [[0, 0], [1, -1]]]),
        ] as [(String, JSONObject)]
    )
    func reportsWhatIsDamaged(field: String, changes: JSONObject) {
        #expect(throws: DamageError(place: "shape \(ItemID.numbered(1))", field: field)) {
            try makeShape(changes)
        }
    }

    @Test func changesKeepUnknownFieldsAndDropForeignExtensions() throws {
        var shape = try makeShape([
            "future": 1, "ext": ["com.example": 1], "rotation": 5,
            "stroke": ["color": "#112233FF", "width": 2, "dash": "dashed", "future": 2],
            "fill": ["color": "#112233FF", "future": 3],
        ])
        shape.frame.x = 11.123_456
        shape.rotation = 0
        shape.stroke?.dash = .solid
        shape.fill = .white
        #expect(shape.fields["future"] == 1)
        #expect(shape.fields["ext"] == nil)
        #expect(shape.fields["frame"] == [11.123, 20, 100, 50])
        #expect(shape.fields["rotation"] == nil)
        #expect(shape.fields["stroke"] == ["color": "#112233FF", "width": 2, "future": 2])
        #expect(shape.fields["fill"] == ["color": "#FFFFFFFF", "future": 3])
        shape.rotation = 90
        shape.stroke = nil
        shape.fill = nil
        #expect(shape.fields["rotation"] == 90)
        #expect(shape.fields["stroke"] == nil && shape.fields["fill"] == nil)
        shape.fill = .white
        #expect(shape.fields["fill"] == ["color": "#FFFFFFFF"])
        let copy = shape.copy(as: .numbered(2))
        #expect(copy.id == .numbered(2) && copy.fields["id"] == .string(ItemID.numbered(2).description))
    }

    @Test func anUnknownKindIsMarked() throws {
        let fields: JSONObject = [
            "type": "shape", "id": .string(ItemID.numbered(1).description), "kind": "star", "frame": [1, 2, 3, 4],
        ]
        let page = Page(id: .numbered(1), width: 100, height: 100, items: [.object(fields)])
        #expect(page.contents.items == [.other(.numbered(1), frame: PageRect(x: 1, y: 2, width: 3, height: 4))])
        #expect(page.contents.damage.isEmpty)
    }

    @Test func labelsAreFoundInGroupsToo() {
        func item(_ number: Int, _ fields: JSONObject) -> JSONValue {
            var fields = fields
            fields["id"] = .string(ItemID.numbered(number).description)
            return .object(fields)
        }
        let box: JSONObject = ["type": "shape", "kind": "ellipse", "frame": [0, 0, 9, 9]]
        var labeled = box
        labeled["text"] = label()
        let items = [
            item(1, box), item(2, ["type": "group", "items": [item(3, labeled)]]),
            item(4, connector(["text": label()])), item(5, connector([:])), item(6, ["type": "ink", "strokes": []]),
        ]
        let page = Page(id: .numbered(1), width: 100, height: 100, items: items)
        #expect(page.contents.labels == ["Web client", "Web client"])
    }

    @Test func movesAndScalesWithItsLabel() throws {
        let line: JSONValue = [
            "p": 0, "from": 0, "to": 10, "x": 20, "baseline": 50, "width": 60, "size": 12, "future": 1,
        ]
        let shape = try makeShape(["radius": 8, "stroke": outline, "text": label(["size": 14, "lines": [line]])])
        let moved = shape.moved(by: PageTransform(a: 1, b: 0, c: 0, d: 1, e: 5, f: -5))
        #expect(moved.frame == PageRect(x: 15, y: 15, width: 100, height: 50))
        #expect(moved.label?.lines[0].x == 25 && moved.label?.lines[0].baseline == 45)
        #expect(moved.kind == shape.kind && moved.stroke == shape.stroke && moved.label?.size == 14)
        let half = PageTransform(a: 0.5, b: 0, c: 0, d: 0.5, e: 0, f: 0)
        let scaled = shape.moved(by: half)
        #expect(scaled.frame == PageRect(x: 5, y: 10, width: 50, height: 25))
        #expect(scaled.kind == .rectangle(radius: 4) && scaled.stroke?.width == 0.75)
        let text = try #require(scaled.label)
        #expect(text.size == 7 && text.lines[0].size == 6 && text.lines[0].width == 30)
        for shape in [moved, scaled] {
            #expect(try PageShape(shape.fields, id: shape.id) == shape)
            #expect(shape.fields["text"]?.object?["lines"]?.elements?.first?.object?["future"] == 1)
        }
        let plain = try makeShape(["text": label()]).moved(by: half)
        #expect(plain.kind == .rectangle(radius: 0) && plain.stroke == nil && plain.label?.lines[0].size == nil)
        let round = try makeShape(["kind": "ellipse"]).moved(by: half)
        #expect(round.kind == .ellipse && round.label == nil)
    }

    @Test func theLabelStaysInTheMiddle() throws {
        let shape = try makeShape(["text": label()])
        let resized = shape.resized(to: PageRect(x: 10, y: 20, width: 140, height: 90))
        #expect(resized.frame.width == 140)
        #expect(resized.label?.lines[0].x == 40 && resized.label?.lines[0].baseline == 70)
    }

    @Test func aNewShapeCanBeReadAgain() throws {
        let corners = [PagePoint(x: 0, y: 0), PagePoint(x: 1, y: 0.25)]
        let kinds: [PageShape.Kind] = [
            .rectangle(radius: 4), .rectangle(radius: 0), .ellipse, .triangle, .diamond, .polygon(corners),
            .polyline(corners),
        ]
        for kind in kinds {
            let shape = PageShape(
                kind: kind,
                frame: PageRect(x: 1, y: 2, width: 3, height: 4),
                stroke: LineStyle(color: .black, width: 1.5, dash: .dashed),
                fill: .white
            )
            #expect(try PageShape(shape.fields, id: shape.id) == shape)
        }
        let plain = PageShape(kind: .ellipse, frame: PageRect(x: 1, y: 2, width: 3, height: 4), stroke: nil)
        #expect(plain.fields.keys == ["type", "id", "kind", "frame"])
        // On a large frame, three decimals could be seen.
        let third = PageShape(kind: .polygon([PagePoint(x: 1.0 / 3, y: 0)]), frame: plain.frame, stroke: nil)
        #expect(third.fields["points"] == [[0.333333, 0]])
    }
}

@Suite struct PageConnectorTests {
    @Test func readsAllFields() throws {
        let fields = connector([
            "from": ["item": .string(ItemID.numbered(2).description), "at": [1, 0.5]], "route": "orthogonal",
            "bends": [[1, 2], [3, 4]], "start": "circle", "end": "triangle", "locked": true, "text": label(),
        ])
        let read = try PageConnector(fields, id: .numbered(1))
        #expect(read.from == .attached(.numbered(2), at: PagePoint(x: 1, y: 0.5)))
        #expect(read.to == .free(PagePoint(x: 30, y: 40)))
        #expect(read.route == .orthogonal)
        #expect(read.bends == [PagePoint(x: 1, y: 2), PagePoint(x: 3, y: 4)])
        #expect(read.start == .circle && read.end == .triangle)
        #expect(read.path.text == "M10 20L30 40")
        #expect(read.stroke.width == 2)
        #expect(read.isLocked)
        #expect(read.label?.lines.count == 1)
    }

    @Test func unknownNamesAreDrawnInAnotherWay() throws {
        let read = try PageConnector(
            connector(["route": "spiral", "start": "heart", "end": "heart"]),
            id: .numbered(1)
        )
        #expect(read.route == .straight && read.start == .none && read.end == .none)
        #expect(read.bends.isEmpty && read.label == nil && !read.isLocked)
    }

    @Test(
        arguments: [
            ("path", ["path": "L0 0"]), ("path", ["path": "M0 0"]), ("path", ["path": "M0 0 Z"]),
            ("path", ["path": "M0 0 L1 1 Z"]), ("path", ["path": "M0 0 L1 1 M2 2 L3 3"]),
            ("path", ["path": nil]), ("stroke", ["stroke": nil]),
            ("stroke", ["stroke": [:]]),
            ("from", ["from": nil]), ("from", ["from": 1]), ("from", ["from": [:]]), ("to", ["to": ["point": [0]]]),
            ("from", ["from": ["item": "../secret", "at": [0, 0]]]),
            ("to", ["to": ["item": "eeeeeeee-0000-4000-8000-000000000002"]]),
            ("to", ["to": ["item": "eeeeeeee-0000-4000-8000-000000000002", "at": [0, 1.5]]]),
            ("bends", ["bends": [[1]]]), ("bends", ["bends": 1]), ("text", ["text": [:]]),
        ] as [(String, JSONObject)]
    )
    func reportsWhatIsDamaged(field: String, changes: JSONObject) {
        #expect(throws: DamageError(place: "connector \(ItemID.numbered(1))", field: field)) {
            try PageConnector(connector(changes), id: .numbered(1))
        }
    }
}

@Suite struct ItemTextTests {
    @Test func readsTheTextAndItsLayout() throws {
        let text = try #require(
            ItemText(
                label([
                    "size": 13, "font": "serif", "color": "#112233FF",
                    "paragraphs": [
                        [
                            "style": "heading",
                            "runs": [
                                ["text": "e\u{301}", "italic": true, "color": "#FFFFFFFF", "font": "mono"],
                                ["text": "b", "bold": false, "strike": true],
                                ["text": "c", "link": "https://example.com"],
                                ["text": "d", "underline": true],
                            ],
                        ],
                        ["style": "future", "runs": []],
                    ],
                    "lines": [
                        ["p": 0, "from": 0, "to": 5, "x": 1, "baseline": 2, "width": 3, "size": 20, "marker": "1."],
                        ["p": 1, "from": 0, "to": 0, "x": 1, "baseline": 2, "width": 0],
                    ],
                ])
            )
        )
        #expect(text.size == 13 && text.font == .serif && text.color == PageColor(rgba: 0x1122_33FF))
        #expect(text.paragraphs.map(\.style) == [.heading, .body])
        let runs = text.paragraphs[0].runs
        #expect(runs.map(\.isBold) == [nil, false, nil, nil])
        #expect(runs.map(\.isItalic) == [true, false, false, false])
        #expect(runs.map(\.isStruck) == [false, true, false, false])
        #expect(runs.map(\.isUnderlined) == [false, false, true, true])
        #expect(runs[0].color == .white && runs[0].font == .mono && runs[1].color == nil && runs[1].font == nil)
        let line = text.lines[0]
        #expect(line.paragraph == 0 && line.range == 0..<5 && line.x == 1 && line.baseline == 2)
        #expect(line.width == 3 && line.size == 20 && line.marker == "1.")
        #expect(text.lines[1].size == nil && text.lines[1].marker == nil)
        #expect(text.plainText == "e\u{301}bcd\n")
    }

    @Test func hasDefaults() throws {
        let text = try #require(ItemText(label()))
        #expect(text.size == 15 && text.font == .sans && text.color == .black)
    }

    @Test(
        arguments: [
            ["paragraphs": nil], ["paragraphs": 1], ["paragraphs": [1]], ["paragraphs": [["runs": [[:]]]]],
            ["paragraphs": [["runs": [1]]]], ["paragraphs": [["runs": [["text": "Web client\n"]]]]], ["lines": nil],
            ["lines": [1]], ["lines": [["p": 0, "from": 0, "to": 10]]], ["size": 0], ["size": 20_000],
            ["size": "large"], ["color": "red"],
        ] as [JSONObject]
    )
    func isNotShownInPart(changes: JSONObject) {
        #expect(ItemText(label(changes)) == nil)
        #expect(ItemText(1) == nil)
    }

    private static let layouts: [([Range<Int>], Bool)] = [
        ([0..<10], true), ([0..<3, 4..<10], true), ([0..<4, 4..<10], true), ([], false), ([0..<9], false),
        ([1..<10], false), ([0..<3, 5..<10], false), ([4..<10, 0..<3], false), ([0..<6, 4..<10], false),
        ([0..<11], false), ([-1..<10], false),
    ]

    /// The text is "Web client", and each range is a line.
    @Test(arguments: layouts)
    func everyCharacterIsInOneLine(lines: [Range<Int>], isComplete: Bool) {
        let lines = lines.map { line -> JSONValue in
            [
                "p": 0, "from": JSONValue(line.lowerBound), "to": JSONValue(line.upperBound), "x": 0, "baseline": 0,
                "width": 1,
            ]
        }
        #expect((ItemText(label(["lines": JSONValue(lines)])) != nil) == isComplete)
    }

    @Test(
        arguments: [
            ["p": 1], ["size": 0.01], ["size": "large"], ["marker": 1], ["width": 0], ["width": -1], ["x": "left"],
            ["from": 11],
        ] as [JSONObject]
    )
    func everyLineCanBeDrawn(changes: JSONObject) {
        var line: JSONObject = ["p": 0, "from": 0, "to": 10, "x": 0, "baseline": 0, "width": 1]
        #expect(ItemText(label(["lines": [.object(line)]])) != nil)
        for key in changes.keys { line[key] = changes[key] }
        #expect(ItemText(label(["lines": [.object(line)]])) == nil)
    }
}
