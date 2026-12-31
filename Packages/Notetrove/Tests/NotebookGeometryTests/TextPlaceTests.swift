import NotebookFormat
import TestSupport
import Testing

@testable import NotebookGeometry

@Suite struct TextPlaceTests {
    private func shape(_ kind: PageShape.Kind, height: Double = 80, rotation: Double = 0) -> PageShape {
        var shape = PageShape(
            kind: kind,
            frame: PageRect(x: 100, y: 200, width: 160, height: height),
            stroke: LineStyle(color: .black, width: 2)
        )
        shape.rotation = rotation
        return shape
    }

    private static let kinds: [PageShape.Kind] = [
        .rectangle(radius: 0), .ellipse, .triangle, .diamond,
        .polygon([PagePoint(x: 0.5, y: 0), PagePoint(x: 1, y: 0.4), PagePoint(x: 0.8, y: 1), PagePoint(x: 0.2, y: 1)]),
    ]

    @Test(arguments: kinds.dropLast()) func theTextIsInsideOfTheOutline(kind: PageShape.Kind) {
        let shape = shape(kind)
        let region = Region(shape.outline)
        #expect(shape.textArea.corners.allSatisfy(region.contains))
        #expect(shape.textArea.width > 60 && shape.textArea.height > 25)
        // There is always some room, however small the shape is.
        let tiny = shape.resized(to: PageRect(x: 0, y: 0, width: 8, height: 8))
        #expect(tiny.textArea.width > 0 && tiny.textArea.height > 0)
    }

    @Test(arguments: kinds, [0.0, 30]) func aShapeGetsTallerForItsText(kind: PageShape.Kind, rotation: Double) {
        let shape = shape(kind, rotation: rotation)
        #expect(shape.fitting(textHeight: 20, moving: .bottom) == shape)
        for (side, fixed) in [(ResizeHandle.bottom, ResizeHandle.top), (.top, .bottom)] {
            let taller = shape.fitting(textHeight: 200, moving: side)
            #expect(abs(taller.textArea.height - 200) < 0.001 && taller.frame.width == 160)
            #expect(taller.place(of: fixed).distance(to: shape.place(of: fixed)) < 0.001)
        }
    }

    // MARK: Connectors

    private func line(_ points: PagePoint..., route: PageConnector.Route = .straight) -> PageConnector {
        var line = PageConnector(from: points[0], to: points[1], stroke: LineStyle(color: .black, width: 2))
        line.route = route
        line.path = .polygon(points, isClosed: false)
        return line
    }

    private func box(of line: PageConnector) -> PageRect {
        let center = line.textCenter(width: 60, height: 20)
        return PageRect(x: center.x - 30, y: center.y - 10, width: 60, height: 20)
    }

    @Test func theTextIsBesideTheLine() {
        let flat = box(of: line(PagePoint(x: 0, y: 100), PagePoint(x: 200, y: 100)))
        #expect(flat == PageRect(x: 70, y: 75, width: 60, height: 20))
        #expect(box(of: line(PagePoint(x: 200, y: 100), PagePoint(x: 0, y: 100))) == flat)
        let steep = box(of: line(PagePoint(x: 100, y: 0), PagePoint(x: 100, y: 200)))
        #expect(steep == PageRect(x: 105, y: 90, width: 60, height: 20))
        #expect(box(of: line(PagePoint(x: 100, y: 200), PagePoint(x: 100, y: 0))) == steep)
    }

    @Test(arguments: Array(stride(from: 0.0, to: 360, by: 15))) func noLineRunsThroughItsText(angle: Double) {
        let way = PageTransform.turning(by: angle * .pi / 180, around: PagePoint(x: 0, y: 0)).applied(
            to: PagePoint(x: 150, y: 0)
        )
        let line = line(PagePoint(x: 300, y: 300), PagePoint(x: 300, y: 300) + way)
        let sides = PathData.polygon(box(of: line).corners).sides
        #expect(sides.allSatisfy { $0.distance(to: line.path.sides[0]) > 4 })
    }

    @Test func theLongestPartHasTheMostRoom() {
        let points = [
            PagePoint(x: 0, y: 0), PagePoint(x: 20, y: 0), PagePoint(x: 20, y: 300), PagePoint(x: 60, y: 300),
        ]
        let bent = line(points[0], points[1], points[2], points[3], route: .orthogonal)
        #expect(box(of: bent) == PageRect(x: 25, y: 140, width: 60, height: 20))
        var curve = line(points[0], points[3], route: .curve)
        curve.path = PathData([.move(points[0]), .cubic(points[1], points[2], points[3])])
        #expect(abs(curve.textCenter(width: 0, height: 0).x - 26) < 8)
    }

    /// Above the lower part, the text would be behind the upright one.
    @Test func noOtherPartOfALineIsInTheWay() {
        let bent = line(
            PagePoint(x: 100, y: 200),
            PagePoint(x: 200, y: 200),
            PagePoint(x: 200, y: 120),
            route: .orthogonal
        )
        for width in [40.0, 120, 180] {
            let center = bent.textCenter(width: width, height: 20)
            let box = PageRect(x: center.x - width / 2, y: center.y - 10, width: width, height: 20)
            let sides = PathData.polygon(box.corners).sides
            #expect(
                !bent.path.sides.contains { side in sides.contains { $0.crosses(side) } || box.contains(side.start) }
            )
        }
        // A thick line needs more room.
        var thick = line(
            PagePoint(x: 100, y: 100),
            PagePoint(x: 300, y: 100),
            PagePoint(x: 300, y: 66),
            PagePoint(x: 160, y: 66),
            route: .orthogonal
        )
        thick.stroke.width = 20
        let place = thick.textCenter(width: 60, height: 18)
        #expect(place.y - 9 > 110 || place.y + 9 < 56)
    }

    /// A large text would touch this curve on both sides of its middle.
    @Test func withoutAFreePlaceTheTextIsBesideTheMiddle() {
        var curve = line(PagePoint(x: 0, y: 0), PagePoint(x: 100, y: 100), route: .curve)
        curve.path = PathData([
            .move(PagePoint(x: 0, y: 0)),
            .cubic(PagePoint(x: 150, y: 0), PagePoint(x: -50, y: 100), PagePoint(x: 100, y: 100)),
        ])
        let place = curve.textCenter(width: 120, height: 120)
        #expect(place.x > 100, "the usual side of a steep line")
    }

    @Test func aShapeHasToHoldTheWidestLetter() {
        let text = ItemText("W", size: 16, color: .black)
        let narrow = shape(.rectangle(radius: 0)).resized(to: PageRect(x: 0, y: 0, width: 30, height: 80))
        #expect(!narrow.canHold(text) && narrow.canHold(nil) && shape(.ellipse).canHold(text))
        for kind in Self.kinds {
            let narrow = shape(kind, rotation: 30).resized(to: PageRect(x: 50, y: 0, width: 8, height: 80))
            let wide = narrow.widened(for: text)
            #expect(wide.canHold(text) && wide.frame.center == narrow.frame.center && wide.widened(for: text) == wide)
        }
    }

    @Test func theTextFollowsItsLine() throws {
        let text = ItemText("Hello", size: 16, color: .black)
        #expect(text.textBox == nil)
        var old = line(PagePoint(x: 0, y: 100), PagePoint(x: 200, y: 100))
        let center = old.textCenter(width: 60, height: 20)
        let baseline = center.y + 16 * ItemText.baselineShift
        old.label = text.withLines([.init(paragraph: 0, range: 0..<5, x: center.x - 30, baseline: baseline, width: 60)])
        var new = old
        new.path = .polygon([PagePoint(x: 100, y: 0), PagePoint(x: 100, y: 200)], isClosed: false)
        let box = try #require(new.placingLabel(as: old).label?.textBox)
        #expect(box == PageRect(x: 105, y: 90, width: 60, height: 20))
        // Other software has put it somewhere else.
        old.label = old.label?.moved(by: .translation(x: 0, y: 30))
        new.label = old.label
        #expect(new.placingLabel(as: old) == new)
        new.label = nil
        #expect(new.placingLabel(as: old) == new)
    }
}
