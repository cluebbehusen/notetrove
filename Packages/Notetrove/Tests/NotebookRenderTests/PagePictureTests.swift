import CoreGraphics
import Foundation
import NotebookFormat
import Testing

@testable import NotebookRender

private func line(
    _ id: UInt32,
    from start: (Double, Double),
    to end: (Double, Double),
    width: Double = 8,
    ink: Ink = .pen,
    color: PageColor = .black
) throws -> Stroke {
    let points = [0, 0.25, 0.5, 0.75, 1].map { position in
        StrokePoint(
            x: start.0 + (end.0 - start.0) * position,
            y: start.1 + (end.1 - start.1) * position,
            width: width
        )
    }
    return try #require(Stroke(id: StrokeID(value: id), ink: ink, color: color, points: points))
}

private func layer(_ strokes: [Stroke], isHighlight: Bool = false) -> JSONValue {
    var fields: JSONObject = [
        "type": .string("ink"), "id": .string(UUID().uuidString.lowercased()),
        "strokes": JSONValue(strokes.map { .object($0.fields) }),
    ]
    fields["blend"] = isHighlight ? .string("multiply") : nil
    return .object(fields)
}

private func picture(_ items: [JSONValue], background: Background? = nil) -> PagePicture {
    PagePicture(Page(id: PageID(), width: 100, height: 200, background: background, items: items).contents)
}

/// The color of the page at a point, as red, green, and blue from 0 to 255.
@InkRendering private func color(_ picture: PagePicture, x: Int, y: Int, isDark: Bool = false) throws -> [Int] {
    let image = try #require(picture.image(of: CGRect(x: x, y: y, width: 1, height: 1), scale: 1, isDark: isDark))
    let data = try #require(image.dataProvider?.data as Data?)
    return data.prefix(3).map(Int.init)
}

@InkRendering @Suite struct PagePictureTests {
    /// A page must not look empty if there is a PDF or an image behind it.
    @Test func aBackgroundThatCannotBeDrawnIsMarked() throws {
        let file = try #require(AssetName(String(repeating: "a", count: 64) + ".pdf"))
        func image(_ background: Background) throws -> CGImage {
            let page = Page(id: PageID(), width: 100, height: 100, background: background, items: [])
            let whole = CGRect(x: 0, y: 0, width: 100, height: 100)
            return try #require(PagePicture(page.contents).image(of: whole, scale: 1))
        }
        let empty = try image(Background())
        let marked = try image(Background(asset: Background.Asset(file: file)))
        #expect(empty.dataProvider?.data != marked.dataProvider?.data)
    }

    @Test func drawsInkWhereItIs() throws {
        let page = picture([layer([try line(1, from: (20, 50), to: (80, 50))])])
        #expect(try color(page, x: 50, y: 50).allSatisfy { $0 < 40 })
        #expect(try color(page, x: 50, y: 150) == [255, 255, 255])
        #expect(try color(page, x: 150, y: 50) == [0, 0, 0])
    }

    /// A page is put together from parts, and nobody should see where they meet.
    @Test func partsFitTogether() throws {
        let page = picture(
            [layer([try line(1, from: (10, 10), to: (90, 190))])],
            background: Background(pattern: Background.Pattern(kind: .grid, spacing: 7))
        )
        let whole = try Bitmap(try #require(page.image(of: CGRect(x: 0, y: 0, width: 100, height: 200), scale: 2)))
        var parts: [UInt8] = []
        for y in stride(from: 0, to: 200, by: 50) {
            parts += try Bitmap(try #require(page.image(of: CGRect(x: 0, y: y, width: 100, height: 50), scale: 2)))
                .pixels
        }
        #expect(parts.count == whole.pixels.count)
        let changed = zip(parts, whole.pixels).count { abs(Int($0) - Int($1)) > 24 }
        #expect(changed == 0)
    }

    @Test func darkPagesHaveLightInk() throws {
        let page = picture([layer([try line(1, from: (20, 50), to: (80, 50))])])
        #expect(try color(page, x: 50, y: 50, isDark: true).allSatisfy { $0 > 200 })
        #expect(try color(page, x: 50, y: 150, isDark: true) == [29, 29, 29])
    }

    @Test func highlighterLetsTheWritingThrough() throws {
        let yellow = PageColor(rgba: 0xFFE0_00FF)
        let marked = try line(1, from: (10, 50), to: (90, 50), width: 30, ink: .marker, color: yellow)
        let written = try line(2, from: (50, 30), to: (50, 70))
        let page = picture([layer([written]), layer([marked], isHighlight: true)])
        #expect(try color(page, x: 50, y: 50).allSatisfy { $0 < 60 })
        let highlighted = try color(page, x: 30, y: 50)
        #expect(highlighted[0] > 200 && highlighted[2] < 120)
        let dark = try color(page, x: 30, y: 50, isDark: true)
        #expect(dark.max().map { $0 > 40 && $0 < 140 } == true)
    }

    @Test func drawsPatterns() throws {
        func lines(_ kind: Background.Pattern.Kind) throws -> [[Int]] {
            let pattern = Background.Pattern(
                kind: kind,
                spacing: 20,
                origin: PagePoint(x: 10.5, y: 40.5),
                color: .black,
                width: 1,
                margin: 70.5,
                marginColor: PageColor(rgba: 0xFF00_00FF)
            )
            let page = picture([], background: Background(pattern: pattern))
            return try [(20, 40), (20, 20), (10, 50), (10, 40), (70, 100)].map { try color(page, x: $0.0, y: $0.1) }
        }
        let white = [255, 255, 255]
        let black = [0, 0, 0]
        let blank = try lines(.blank)
        #expect(blank[0] == white && blank[1] == white && blank[4][1] < 120 && blank[4][0] == 255)
        let ruled = try lines(.ruled)
        #expect(ruled[0] == black && ruled[1] == white && ruled[2] == white)
        let grid = try lines(.grid)
        #expect(grid[0] == black && grid[1] == white && grid[2] == black)
        let dots = try lines(.dots)
        #expect(dots[0] == white && dots[2] == white && dots[3][0] < 120)
    }

    /// Each part of a page and the whole page have to show the same lines.
    @Test func densePatternsAreDrawnAlikeEverywhere() throws {
        func page(_ kind: Background.Pattern.Kind) -> PagePicture {
            let pattern = Background.Pattern(kind: kind, spacing: 1, color: .black, width: 0.5)
            let background = Background(pattern: pattern)
            return PagePicture(Page(id: PageID(), width: 100, height: 3000, background: background, items: []).contents)
        }
        for (kind, isDrawn) in [(Background.Pattern.Kind.ruled, true), (.dots, false)] {
            let whole = try #require(page(kind).image(of: CGRect(x: 0, y: 0, width: 100, height: 3000), scale: 1))
            let part = try #require(page(kind).image(of: CGRect(x: 0, y: 1000, width: 100, height: 100), scale: 1))
            #expect(try Bitmap(whole).pixels.contains { $0 < 250 } == isDrawn)
            #expect(try Bitmap(part).pixels.contains { $0 < 250 } == isDrawn)
        }
    }

    @Test func marksThePlaceOfItemsItCannotDraw() throws {
        let item = JSONValue.object([
            "type": .string("hologram"), "id": .string(UUID().uuidString.lowercased()),
            "frame": .integers([20, 20, 50, 50]),
        ])
        let group = JSONValue.object([
            "type": .string("group"), "id": .string(UUID().uuidString.lowercased()), "items": JSONValue([item]),
        ])
        #expect(try (22...28).contains { try color(picture([group]), x: $0, y: 20)[0] < 220 })
        #expect(try color(picture([group]), x: 45, y: 45) == [255, 255, 255])
    }

    /// Nothing is cut off at the origin, and there are no lines on it.
    @Test func aCanvasGoesOnInAllDirections() throws {
        let far = try line(1, from: (-90, -50), to: (-10, -50))
        let picture = PagePicture(Page(canvas: PageID(), items: [layer([far])]).contents)
        #expect(try color(picture, x: -50, y: -50)[0] < 40)
        #expect(try color(picture, x: 5000, y: 96) == [255, 255, 255])
        #expect(!picture.isEmpty(in: CGRect(x: -100, y: -100, width: 60, height: 60)))
        #expect(picture.isEmpty(in: CGRect(x: 0, y: 0, width: 5000, height: 5000)))
        let shape = PageShape(kind: .ellipse, frame: PageRect(x: 50, y: 50, width: 9, height: 9), stroke: nil)
        let other = PagePicture(Page(canvas: PageID(), items: [.object(shape.fields)]).contents)
        #expect(!other.isEmpty(in: CGRect(x: 0, y: 0, width: 50, height: 50)))
        #expect(other.isEmpty(in: CGRect(x: 0, y: 0, width: 40, height: 40)))
    }

    @Test func movedInkIsDrawnWithoutPaper() throws {
        let strokes = try (1...2).map { try line($0, from: (10, 20 * Double($0)), to: (90, 20 * Double($0))) }
        let contents = Page(id: PageID(), width: 100, height: 200, items: [layer(strokes)]).contents
        let rest = PagePicture(contents.removing(PageSelection(strokes: [StrokeID(value: 1)])))
        #expect(try color(rest, x: 50, y: 20) == [255, 255, 255])
        #expect(try color(rest, x: 50, y: 40)[0] < 40)
        let moved = PagePicture(contents.keeping(PageSelection(strokes: [StrokeID(value: 1)])))
        let image = try #require(moved.objectsImage(of: CGRect(x: 50, y: 0, width: 1, height: 60), scale: 1))
        let data = try #require(image.dataProvider?.data as Data?)
        #expect(data[20 * image.bytesPerRow + 3] > 200)
        #expect(data[40 * image.bytesPerRow + 3] == 0)
    }

    @Test func reusesWhatHasNotChanged() throws {
        let strokes = try (1...3).map { try line($0, from: (10, 10 * Double($0)), to: (90, 10 * Double($0))) }
        let old = picture([layer(Array(strokes.prefix(2)))])
        let new = PagePicture(
            Page(id: PageID(), width: 100, height: 200, items: [layer(Array(strokes.dropFirst()))]).contents,
            reusing: old
        )
        #expect(new.bounds(of: PageSelection(strokes: [StrokeID(value: 1)])) == nil)
        let bounds = try #require(new.bounds(of: PageSelection(strokes: [StrokeID(value: 2), StrokeID(value: 3)])))
        #expect(bounds.minY < 20 && bounds.maxY > 30)
        #expect(try color(new, x: 50, y: 30)[0] < 40)
        #expect(try color(new, x: 50, y: 10) == [255, 255, 255])
    }
}

@InkRendering @Suite struct InkEraserTests {
    private func erase(_ stroke: Stroke, at points: (Double, Double)..., radius: Double) -> [Stroke]? {
        InkEraser.remains(of: stroke, erasedAlong: points.map { PagePoint(x: $0.0, y: $0.1) }, radius: radius) {
            StrokeID(UUID())
        }
    }

    @Test func removesExactlyWhatIsUnderIt() throws {
        let stroke = try line(1, from: (10, 50), to: (90, 50))
        let rest = try #require(erase(stroke, at: (50, 50), radius: 10))
        #expect(!rest.isEmpty)
        #expect(rest.allSatisfy { $0.id != stroke.id })
        let page = picture([layer(rest)])
        #expect(try color(page, x: 50, y: 50) == [255, 255, 255])
        #expect(try color(page, x: 43, y: 50) == [255, 255, 255])
        #expect(try color(page, x: 36, y: 50)[0] < 60)
        #expect(try color(page, x: 64, y: 50)[0] < 60)
    }

    @Test func leavesOtherStrokesAlone() throws {
        #expect(erase(try line(1, from: (10, 50), to: (90, 50)), at: (50, 150), radius: 10) == nil)
    }

    @Test func canEraseEverything() throws {
        let rest = erase(try line(1, from: (40, 50), to: (60, 50)), at: (20, 50), (80, 50), radius: 30)
        #expect(rest?.isEmpty == true)
    }

    @Test func erasingAgainAddsUp() throws {
        let stroke = try line(1, from: (10, 50), to: (90, 50))
        let once = try #require(erase(stroke, at: (30, 50), radius: 5))
        let twice = once.flatMap { erase($0, at: (70, 50), radius: 5) ?? [$0] }
        let page = picture([layer(twice)])
        #expect(try color(page, x: 30, y: 50) == [255, 255, 255])
        #expect(try color(page, x: 70, y: 50) == [255, 255, 255])
        #expect(try color(page, x: 50, y: 50)[0] < 60)
    }
}
