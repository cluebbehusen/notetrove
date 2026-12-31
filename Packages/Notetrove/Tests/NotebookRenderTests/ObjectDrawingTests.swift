import CoreGraphics
import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookRender

private let red: JSONValue = "#FF0000FF"
private let blue: JSONValue = "#0000FFFF"

private func item(_ fields: JSONObject) -> JSONValue {
    var fields = fields
    fields["id"] = .string(ItemID().description)
    return .object(fields)
}

private func shape(_ changes: JSONObject = [:]) -> JSONValue {
    var fields: JSONObject = [
        "type": "shape", "kind": "rectangle", "frame": [20, 20, 60, 40], "fill": ["color": red],
        "stroke": ["color": blue, "width": 4],
    ]
    for key in changes.keys {
        fields[key] = changes[key] == .null ? nil : changes[key]
    }
    return item(fields)
}

private func connector(_ changes: JSONObject = [:]) -> JSONValue {
    var fields: JSONObject = [
        "type": "connector", "from": ["point": [10, 100]], "to": ["point": [90, 100]], "path": "M10 100 L90 100",
        "stroke": ["color": blue, "width": 4],
    ]
    for key in changes.keys {
        fields[key] = changes[key]
    }
    return item(fields)
}

/// The colors at some points of a page with these items: w for white, r for red, b for blue, and ? for others.
@InkRendering private func colors(_ items: [JSONValue], at points: [(Int, Int)], isDark: Bool = false) throws -> String
{
    let page = Page(id: PageID(), width: 100, height: 200, items: items)
    try #require(page.contents.damage.isEmpty)
    let picture = PagePicture(page.contents)
    return try points.reduce(into: "") { text, point in
        let place = CGRect(x: point.0, y: point.1, width: 1, height: 1)
        let image = try #require(picture.image(of: place, scale: 1, isDark: isDark))
        switch try #require(image.dataProvider?.data as Data?).prefix(3).map(Int.init) {
        case [255, 255, 255]: text += "w"
        case let color where color[0] > 220 && color[1] < 50 && color[2] < 50: text += "r"
        case let color where color[0] < 50 && color[1] < 50 && color[2] > 220: text += "b"
        default: text += "?"
        }
    }
}

@InkRendering @Suite struct ObjectDrawingTests {
    @Test func fillsAndOutlinesShapes() throws {
        let points = [(50, 40), (20, 40), (50, 20), (10, 40), (20, 20)]
        #expect(try colors([shape()], at: points) == "rbbwb")
        #expect(try colors([shape(["kind": "ellipse"])], at: points) == "rbbww")
        #expect(try colors([shape(["fill": nil])], at: points) == "wbbwb")
        #expect(try colors([shape(["stroke": nil])], at: points) == "rrrwr")
        let line = shape(["kind": "polyline", "points": [[0, 0.5], [1, 0.5]]])
        #expect(try colors([line], at: [(50, 40), (50, 55)]) == "bw")
    }

    @Test func turnsShapes() throws {
        #expect(try colors([shape(["rotation": 90])], at: [(50, 15), (25, 40), (50, 40)]) == "rwr")
    }

    @Test func dashesLeaveGaps() throws {
        let dashed = connector(["stroke": ["color": blue, "width": 4, "dash": "dashed"]])
        #expect(try colors([dashed], at: [(18, 100), (32, 100), (48, 100)]) == "bwb")
        let dotted = connector(["stroke": ["color": blue, "width": 4, "dash": "dotted"]])
        #expect(try colors([dotted], at: [(10, 100), (14, 100)]) == "bw")
    }

    /// A head is as wide as it is described, also if the line is dashed.
    @Test func drawsHeads() throws {
        let arrow = connector(["end": "triangle", "stroke": ["color": blue, "width": 4, "dash": "dashed"]])
        #expect(try colors([arrow], at: [(79, 97), (79, 103), (70, 104), (86, 100)]) == "bbwb")
        #expect(try colors([connector()], at: [(79, 97), (50, 100)]) == "wb")
        let open = connector(["start": "arrow"])
        #expect(try colors([open], at: [(23, 94), (23, 97)]) == "bw")
    }

    @Test func itemsLieOnEachOtherInTheirOrder() throws {
        func layer(_ id: Int) -> JSONValue {
            item(["type": "ink", "strokes": [stroke(id, x: 45, y: 35, changes: ["color": blue])]])
        }
        let ink = layer(1)
        #expect(try colors([ink, shape()], at: [(50, 40)]) == "r")
        #expect(try colors([shape(), ink], at: [(50, 40)]) == "b")
        let group = item(["type": "group", "items": [layer(2)]])
        #expect(try colors([group, shape(), ink], at: [(50, 40)]) == "b")
        #expect(try colors([group, shape()], at: [(50, 40)]) == "r")
        #expect(try colors([shape(), group], at: [(50, 40)]) == "b")
    }

    @Test func darkPagesHaveLightLinesAndDarkAreas() throws {
        func brightness(_ color: JSONValue, x: Int) throws -> Int {
            let shape = shape(["fill": ["color": color], "stroke": ["color": color, "width": 4]])
            let page = Page(id: PageID(), width: 100, height: 200, items: [shape])
            let place = CGRect(x: x, y: 40, width: 1, height: 1)
            let image = try #require(PagePicture(page.contents).image(of: place, scale: 1, isDark: true))
            return try #require(image.dataProvider?.data as Data?).prefix(3).map(Int.init).reduce(0, +) / 3
        }
        #expect(try brightness("#33415CFF", x: 20) > 120)
        let area = try brightness("#EAF1FBFF", x: 50)
        #expect(area > 32 && area < 60)
    }

    // MARK: Text

    private func label(_ changes: JSONObject = [:], line: JSONObject = [:]) -> JSONValue {
        var run: JSONObject = ["text": "HHHHHHHH"]
        for key in changes.keys { run[key] = changes[key] }
        var place: JSONObject = ["p": 0, "from": 0, "to": 8, "x": 20, "baseline": 60, "width": 60]
        for key in line.keys { place[key] = line[key] }
        let paragraph: JSONValue = ["runs": [.object(run)]]
        return shape([
            "fill": nil, "stroke": nil,
            "text": ["size": 20, "color": blue, "paragraphs": [paragraph], "lines": [.object(place)]],
        ])
    }

    /// Where something is drawn on a page with this item.
    private func box(of item: JSONValue) throws -> CGRect {
        let page = Page(id: PageID(), width: 100, height: 200, items: [item])
        let whole = CGRect(x: 0, y: 0, width: 100, height: 200)
        let pixels = try Bitmap(try #require(PagePicture(page.contents).image(of: whole, scale: 1))).pixels
        let marked = pixels.indices.filter { pixels[$0] < 200 }.map { ($0 % 100, $0 / 100) }
        guard let left = marked.map(\.0).min(), let right = marked.map(\.0).max(), let top = marked.map(\.1).min(),
            let bottom = marked.map(\.1).max()
        else { return .null }
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }

    @Test func aLineIsWhereItIsStored() throws {
        let usual = try box(of: label())
        #expect(abs(usual.minX - 21) <= 1 && abs(usual.maxX - 79) <= 1)
        #expect(abs(usual.maxY - 60) <= 1 && (42...49).contains(usual.minY))
        let narrow = try box(of: label(line: ["width": 30]))
        #expect(abs(narrow.maxX - 50) <= 1 && abs(narrow.minY - usual.minY) <= 1)
        let small = try box(of: label(line: ["size": 10]))
        #expect(small.height < usual.height * 0.6)
        let marked = try box(of: label(line: ["marker": "H"]))
        #expect(marked.minX < 10 && marked.minX > -1)
    }

    @Test func everyLineHasItsPartOfTheText() throws {
        let text: JSONValue = [
            "size": 20, "paragraphs": [["runs": [["text": "\u{1F600}H"], ["text": "HH"]]]],
            "lines": [
                ["p": 0, "from": 0, "to": 1, "x": 200, "baseline": 20, "width": 20],
                ["p": 0, "from": 1, "to": 4, "x": 20, "baseline": 60, "width": 45],
            ],
        ]
        let lines = try box(of: shape(["fill": nil, "stroke": nil, "text": text]))
        #expect(abs(lines.minX - 21) <= 1 && abs(lines.maxX - 64) <= 1)
        #expect(lines.minY > 40 && abs(lines.maxY - 60) <= 1)
    }

    @Test func stylesChangeTheLook() throws {
        func look(_ item: JSONValue) throws -> [UInt8] {
            let page = Page(id: PageID(), width: 100, height: 200, items: [item])
            let place = CGRect(x: 0, y: 30, width: 100, height: 40)
            return try Bitmap(try #require(PagePicture(page.contents).image(of: place, scale: 2))).pixels
        }
        let usual = try look(label())
        let changes: [JSONObject] = [
            ["bold": true], ["italic": true], ["underline": true], ["strike": true], ["font": "serif"],
            ["font": "mono"], ["font": "rounded"], ["color": red],
        ]
        let looks = try changes.map { try look(label($0)) }
        #expect(Set(looks + [usual]).count == changes.count + 1)
        let ink = usual.count { $0 < 200 }
        #expect(looks[0].count { $0 < 200 } > ink && looks[3].count { $0 < 200 } > ink)
    }

    /// A part of the page can contain the label and nothing else of its shape.
    @Test func labelsOutsideOfTheirShapeAreInEveryPart() throws {
        let item = label(line: ["x": 20, "baseline": 150])
        let page = Page(id: PageID(), width: 100, height: 200, items: [item])
        let part = CGRect(x: 0, y: 130, width: 100, height: 30)
        let image = try #require(PagePicture(page.contents).image(of: part, scale: 1))
        #expect(try Bitmap(image).pixels.contains { $0 < 100 })
    }

    /// The numbers belong to the Hebrew sentence, also if they are on a line of their own.
    @Test func aLineKeepsTheDirectionOfItsParagraph() throws {
        func look(_ text: String, from start: Int) throws -> [UInt8] {
            let count = text.unicodeScalars.count
            var lines: [JSONValue] = [
                ["p": 0, "from": JSONValue(start), "to": JSONValue(count), "x": 5, "baseline": 60, "width": 90]
            ]
            if start > 0 {
                lines.insert(
                    ["p": 0, "from": 0, "to": JSONValue(start), "x": 5, "baseline": 190, "width": 50],
                    at: 0
                )
            }
            let text: JSONValue = [
                "size": 14, "paragraphs": [["runs": [["text": .string(text)]]]], "lines": JSONValue(lines),
            ]
            let page = Page(
                id: PageID(),
                width: 100,
                height: 200,
                items: [shape(["fill": nil, "stroke": nil, "text": text])]
            )
            let part = CGRect(x: 0, y: 30, width: 100, height: 40)
            return try Bitmap(try #require(PagePicture(page.contents).image(of: part, scale: 1))).pixels
        }
        let together = try look("\u{5E9}\u{5DC}\u{5D5}\u{5DD} 123 - abc", from: 5)
        #expect(try look("123 - abc", from: 0) != together)
        #expect(try look("abc - 123", from: 0) == together)
    }

    /// Nobody could wait for a billion dashes.
    @Test func veryLongLinesHaveNoDashes() throws {
        let line = connector([
            "path": "M10 100 L900000 100", "stroke": ["color": blue, "width": 0.001, "dash": "dotted"],
        ])
        let start = ContinuousClock.now
        _ = try colors([line, connector(["stroke": ["color": blue, "width": 0, "dash": "dotted"]])], at: [(50, 100)])
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func connectorsHaveLabels() throws {
        let text: JSONValue = [
            "size": 20, "color": blue, "paragraphs": [["runs": [["text": "HHHH"]]]],
            "lines": [["p": 0, "from": 0, "to": 4, "x": 30, "baseline": 90, "width": 40]],
        ]
        #expect(try box(of: connector(["text": text])).minY < 80)
        #expect(try box(of: connector()).minY > 95)
    }
}

@Suite struct ShapePathTests {
    @Test func isWhereTheShapeIs() {
        let frame = PageRect(x: 10, y: 20, width: 80, height: 40)
        var shape = PageShape(kind: .rectangle(radius: 0), frame: frame, stroke: LineStyle(color: .black, width: 2))
        #expect(shape.path.boundingBox == CGRect(x: 10, y: 20, width: 80, height: 40))
        shape.rotation = 90
        let turned = shape.path.boundingBox
        #expect(abs(turned.minX - 30) < 0.001 && abs(turned.width - 40) < 0.001 && abs(turned.height - 80) < 0.001)
    }

    @Test func itsLineIsLightOnDarkPaper() throws {
        let style = LineStyle(color: .black, width: 2)
        let light = try #require(style.color(isDark: false).components)
        let dark = try #require(style.color(isDark: true).components)
        #expect(light[0] < 0.1 && dark[0] > 0.8)
    }
}
