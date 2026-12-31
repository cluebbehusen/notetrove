import NotebookFormat
import NotebookGeometry
import TestSupport
import Testing

private let frame = PageRect(x: 10, y: 20, width: 100, height: 40)

private func shape(_ kind: PageShape.Kind, rotation: Double = 0) -> PageShape {
    var shape = PageShape(kind: kind, frame: frame, stroke: nil)
    shape.rotation = rotation
    return shape
}

private func connector(_ path: String, start: String = "none", end: String = "none") throws -> PageConnector {
    let fields: [(String, JSONValue)] = [
        ("type", .string("connector")), ("id", .string(ItemID().description)), ("path", .string(path)),
        ("from", .object(["point": JSONValue([JSONValue(0), JSONValue(0)])])),
        ("to", .object(["point": JSONValue([JSONValue(0), JSONValue(0)])])),
        ("stroke", .object(["color": .string("#000000FF"), "width": .number(2.5)])),
        ("start", .string(start)), ("end", .string(end)),
    ]
    let item = fields.reduce(into: JSONObject()) { $0[$1.0] = $1.1 }
    let page = Page(id: PageID(), width: 100, height: 100, items: [.object(item)])
    guard case .connector(let connector)? = page.contents.items.first else { throw NotAConnector() }
    return connector
}

private struct NotAConnector: Error {}

@Suite struct ShapeOutlineTests {
    @Test func everyKindHasItsOutline() {
        let half = [PagePoint(x: 0, y: 1), PagePoint(x: 0.5, y: 0), PagePoint(x: 1, y: 1)]
        #expect(shape(.rectangle(radius: 0)).outline.text == "M10 20L110 20L110 60L10 60Z")
        #expect(shape(.triangle).outline.text == "M60 20L110 60L10 60Z")
        #expect(shape(.diamond).outline.text == "M60 20L110 40L60 60L10 40Z")
        #expect(shape(.polygon(half)).outline.text == "M10 60L60 20L110 60Z")
        #expect(shape(.polyline(half)).outline.text == "M10 60L60 20L110 60")
    }

    @Test func roundCornersEndWhereTheSideBegins() {
        let points = shape(.rectangle(radius: 8)).outline.points
        #expect(points.first == PagePoint(x: 18, y: 20) && points.last == PagePoint(x: 18, y: 20))
        #expect(points.contains(PagePoint(x: 110, y: 28)) && points.contains(PagePoint(x: 10, y: 52)))
        #expect(points.allSatisfy { (10...110).contains($0.x) && (20...60).contains($0.y) })
        // At most half of the shorter side is round.
        #expect(shape(.rectangle(radius: 90)).outline == shape(.rectangle(radius: 20)).outline)
    }

    @Test func anEllipseTouchesItsFrame() {
        let points = shape(.ellipse).outline.points
        #expect(points.map(\.x).max() == 110 && points.map(\.y).max() == 60)
        #expect(points.contains(PagePoint(x: 60, y: 60)) && points.contains(PagePoint(x: 10, y: 40)))
    }

    @Test func turnsAroundItsCenter() {
        let turned = shape(.triangle, rotation: 90)
        let top = turned.turn.applied(to: turned.outline.points[0])
        #expect(abs(top.x - 80) < 0.001 && abs(top.y - 40) < 0.001)
        #expect(abs(turned.bounds.width - 40) < 0.001 && abs(turned.bounds.height - 100) < 0.001)
        #expect(shape(.triangle).turn == .identity && shape(.triangle).bounds == frame)
        #expect(shape(.triangle).drawnBounds == frame)
    }
}

@Suite struct ConnectorOutlineTests {
    @Test func aLineHasNoHeads() throws {
        let outline = ConnectorOutline(try connector("M0 0L100 0"))
        #expect(outline.heads.isEmpty)
        #expect(outline.line.text == "M0 0L100 0")
    }

    /// With this width, a head is 10 points long.
    @Test(arguments: [
        ("triangle", "M100 0L90 4.2L90 -4.2Z", true, 92.0), ("diamond", "M100 0L94 4L88 0L94 -4Z", true, 90.4),
        ("arrow", "M90 5L100 0L90 -5", false, 100), ("bar", "M100 5L100 -5", false, 100),
    ])
    func everyHeadHasItsPlace(kind: String, path: String, isFilled: Bool, end: Double) throws {
        let outline = ConnectorOutline(try connector("M0 0L100 0", end: kind))
        #expect(outline.heads.map(\.path.text) == [path])
        #expect(outline.heads.map(\.isFilled) == [isFilled])
        #expect(outline.line.points.last == PagePoint(x: end, y: 0))
        #expect(outline.line.points.first == PagePoint(x: 0, y: 0))
    }

    @Test func aCircleLiesBehindTheTip() throws {
        let outline = ConnectorOutline(try connector("M0 0L0 100", start: "circle"))
        let points = try #require(outline.heads.first?.path.points)
        #expect(abs((points.map(\.y).max() ?? 0) - 7) < 0.001 && abs((points.map(\.x).max() ?? 0) - 3.5) < 0.001)
        #expect(points.map(\.y).min() == 0)
        #expect(outline.heads[0].isFilled)
        let start = try #require(outline.line.points.first)
        #expect(abs(start.y - 5.6) < 0.001)
    }

    @Test func headsFollowTheEndOfACurve() throws {
        let quadratic = ConnectorOutline(try connector("M0 0Q100 0 100 50", start: "arrow", end: "triangle"))
        #expect(quadratic.line.text == "M0 0Q100 0 100 42")
        #expect(quadratic.heads.map(\.path.text) == ["M100 50L95.8 40L104.2 40Z", "M10 -5L0 0L10 5"])
        let cubic = ConnectorOutline(try connector("M0 0C10 0 50 0 100 0", start: "triangle", end: "triangle"))
        #expect(cubic.line.text == "M8 0C10 0 50 0 92 0")
    }

    @Test func aShortLineIsNotTurnedAround() throws {
        let outline = ConnectorOutline(try connector("M0 0L5 0", end: "triangle"))
        #expect(outline.line.text == "M0 0L5 0")
        #expect(outline.heads.count == 1)
        #expect(ConnectorOutline(try connector("M3 3L3 3", end: "triangle")).heads.isEmpty)
        let both = ConnectorOutline(try connector("M0 0L12 0", start: "triangle", end: "triangle"))
        #expect(both.line.text == "M0 0L12 0" && both.heads.count == 2)
    }

    @Test func theBoxContainsTheHeads() throws {
        let bounds = try connector("M0 0L100 0", end: "bar").bounds
        #expect(bounds == PageRect(x: -1.25, y: -6.25, width: 102.5, height: 12.5))
    }
}

@Suite struct DrawnBoundsTests {
    private func label(marker: JSONValue? = nil) -> JSONValue {
        var line: JSONObject = [
            "p": JSONValue(0), "from": JSONValue(0), "to": JSONValue(3), "x": JSONValue(200),
            "baseline": JSONValue(100),
            "width": JSONValue(30),
        ]
        line["marker"] = marker
        let runs = JSONValue([.object(["text": .string("Box")])])
        return .object([
            "size": JSONValue(10), "paragraphs": JSONValue([.object(["runs": runs])]),
            "lines": JSONValue([.object(line)]),
        ])
    }

    private func item(_ type: String, _ fields: JSONObject) throws -> PageItem {
        var item: JSONObject = [
            "type": .string(type), "id": .string(ItemID().description),
            "stroke": .object(["color": .string("#000000FF"), "width": JSONValue(4)]),
        ]
        for key in fields.keys { item[key] = fields[key] }
        let page = Page(id: PageID(), width: 100, height: 100, items: [.object(item)])
        return try #require(page.contents.items.first)
    }

    @Test func containTheLineAndTheLabel() throws {
        let frame = JSONValue([10, 20, 100, 40].map { JSONValue($0) })
        guard case .shape(let plain) = try item("shape", ["kind": .string("ellipse"), "frame": frame]),
            case .shape(let labeled) = try item(
                "shape",
                ["kind": .string("ellipse"), "frame": frame, "text": label(marker: .string("1."))]
            )
        else { throw NotAConnector() }
        #expect(plain.drawnBounds == PageRect(x: 8, y: 18, width: 104, height: 44))
        #expect(labeled.label?.bounds == PageRect(x: 159, y: 88, width: 76, height: 17))
        #expect(labeled.drawnBounds == PageRect(x: 8, y: 18, width: 227, height: 87))
        #expect(labeled.bounds == plain.bounds)
        let nothing = JSONValue.object(["paragraphs": JSONValue([]), "lines": JSONValue([])])
        guard
            case .shape(let empty) = try item(
                "shape",
                ["kind": .string("ellipse"), "frame": frame, "text": nothing]
            )
        else { throw NotAConnector() }
        #expect(empty.drawnBounds == plain.drawnBounds)
    }

    @Test func aConnectorHasALabelToo() throws {
        let end = JSONValue.object(["point": JSONValue([JSONValue(0), JSONValue(0)])])
        guard
            case .connector(let connector) = try item(
                "connector",
                ["path": .string("M0 0L10 0"), "from": end, "to": end, "text": label()]
            )
        else { throw NotAConnector() }
        #expect(connector.bounds == PageRect(x: -2, y: -2, width: 237, height: 107))
    }
}
