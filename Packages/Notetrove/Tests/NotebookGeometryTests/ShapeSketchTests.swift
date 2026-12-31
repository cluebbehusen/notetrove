import Foundation
import NotebookFormat
import TestSupport
import Testing

@testable import NotebookGeometry

/// Draws like a person: not quite straight, a little beside the corners, and with ends that don't meet exactly.
private struct Hand {
    var random: SeededGenerator
    /// As a part of the size of the shape.
    var wobble = 0.012

    init(_ seed: UInt64) {
        random = SeededGenerator(seed: seed)
    }

    mutating func draw(_ corners: [PagePoint], size: Double = 200) -> [PagePoint] {
        let corners = corners.map { corner in
            PagePoint(
                x: corner.x + .random(in: -0.03...0.03, using: &random) * size,
                y: corner.y + .random(in: -0.03...0.03, using: &random) * size
            )
        }
        return zip(corners, corners.dropFirst()).flatMap { start, end -> [PagePoint] in
            let bend = Double.random(in: -0.02...0.02, using: &random) * size
            let direction = end - start
            let across = PagePoint(x: -direction.y, y: direction.x) * (1 / max(start.distance(to: end), 1))
            return (0..<20).map { step in
                let position = Double(step) / 20
                let shake = Double.random(in: -wobble...wobble, using: &random) * size * 0.3
                return start + direction * position + across * (sin(position * .pi) * bend + shake)
            }
        } + corners.suffix(1)
    }

    mutating func ellipse(width: Double, height: Double, turned: Double = 0) -> [PagePoint] {
        let start = Double.random(in: 0...(2 * .pi), using: &random)
        let place = PageTransform.turning(by: turned, around: PagePoint(x: 0, y: 0))
        return (0...80).map { step in
            let angle = start + Double(step) / 80 * 2 * .pi * 1.02
            let radius = 1 + 0.02 * sin(angle * 2 + start) + .random(in: -0.004...0.004, using: &random)
            return place.applied(to: PagePoint(x: cos(angle) * width / 2 * radius, y: sin(angle) * height / 2 * radius))
        }
    }
}

private func points(_ pairs: (Double, Double)...) -> [PagePoint] {
    pairs.map { PagePoint(x: $0.0, y: $0.1) }
}

private let seeds = Array(UInt64(1)...12)

@Suite struct ShapeSketchTests {
    private func kind(of sketch: ShapeSketch?) -> String {
        switch sketch {
        case .line: "line"
        case .arrow: "arrow"
        case .shape(.rectangle, _, _): "rectangle"
        case .shape(.ellipse, _, _): "ellipse"
        case .shape(.triangle, _, _): "triangle"
        case .shape(.diamond, _, _): "diamond"
        case .shape(.polygon(let points), _, _): "polygon \(points.count)"
        case .shape: "other"
        case nil: "nothing"
        }
    }

    @Test(arguments: seeds) func knowsRoughShapes(seed: UInt64) {
        var hand = Hand(seed)
        let shapes: [(String, [PagePoint])] = [
            ("rectangle", points((0, 0), (200, 0), (200, 120), (0, 120), (0, 0))),
            ("rectangle", points((0, 200), (0, 0), (90, 0), (90, 200), (0, 200))),
            ("rectangle", points((80, 0), (200, 0), (200, 120), (0, 120), (0, 0), (80, 0))),
            ("triangle", points((100, 0), (200, 170), (0, 170), (100, 0))),
            ("polygon 3", points((0, 0), (0, 190), (200, 190), (0, 0))),
            ("diamond", points((100, 0), (200, 80), (100, 160), (0, 80), (100, 0))),
            ("polygon 5", points((100, 0), (200, 75), (160, 190), (40, 190), (0, 75), (100, 0))),
            ("line", points((0, 0), (200, 90))),
            ("arrow", points((0, 0), (200, 0), (165, -28), (200, 0), (165, 28))),
            ("arrow", points((0, 0), (0, 200), (25, 165), (0, 200), (-25, 165))),
        ]
        for (name, corners) in shapes {
            #expect(kind(of: ShapeSketch(hand.draw(corners))) == name)
            if !["line", "arrow"].contains(name) {
                #expect(kind(of: ShapeSketch(hand.draw(corners).reversed())) == name)
            }
        }
        #expect(kind(of: ShapeSketch(hand.ellipse(width: 200, height: 200))) == "ellipse")
        #expect(kind(of: ShapeSketch(hand.ellipse(width: 260, height: 90))) == "ellipse")
    }

    @Test func aRoughBoxBecomesExact() throws {
        var hand = Hand(3)
        guard
            case .shape(.rectangle(let radius), let frame, let rotation)? = ShapeSketch(
                hand.draw(points((50, 40), (250, 40), (250, 160), (50, 160), (50, 40)))
            )
        else {
            Issue.record("not a rectangle")
            return
        }
        #expect(radius == 0 && rotation == 0)
        #expect(abs(frame.x - 50) < 12 && abs(frame.y - 40) < 12)
        #expect(abs(frame.width - 200) < 20 && abs(frame.height - 120) < 20)
    }

    @Test func aNearSquareBecomesASquare() throws {
        guard case .shape(_, let frame, _)? = ShapeSketch(points((0, 0), (100, 0), (100, 104), (0, 104), (0, 0))) else {
            Issue.record("not a shape")
            return
        }
        #expect(frame.width == frame.height && abs(frame.width - 102) < 0.5)
    }

    @Test func aTiltedOvalStaysTilted() throws {
        var hand = Hand(5)
        guard
            case .shape(.ellipse, let frame, let rotation)? = ShapeSketch(
                hand.ellipse(width: 220, height: 110, turned: .pi / 5)
            )
        else {
            Issue.record("not an ellipse")
            return
        }
        #expect(abs(rotation - 36) < 4)
        #expect(abs(frame.width - 220) < 14 && abs(frame.height - 110) < 14)
        #expect(abs(frame.center.x) < 6 && abs(frame.center.y) < 6)
    }

    @Test func nearlyLevelLinesBecomeLevel() {
        let start = PagePoint(x: 0, y: 0)
        #expect(ShapeSketch.leveled(PagePoint(x: 200, y: 8), from: start) == PagePoint(x: 200, y: 0))
        #expect(ShapeSketch.leveled(PagePoint(x: -6, y: 200), from: start) == PagePoint(x: 0, y: 200))
        #expect(ShapeSketch.leveled(PagePoint(x: 200, y: 90), from: start) == PagePoint(x: 200, y: 90))
        // What was drawn stays as it is, because a shape can be at the end.
        #expect(ShapeSketch(points((0, 0), (200, 8))) == .line(from: start, to: PagePoint(x: 200, y: 8)))
    }

    @Test func aSmallHookAtTheEndIsIgnored() {
        let line = points((0, 0), (50, 25), (100, 50), (150, 75), (200, 100), (199, 104))
        #expect(kind(of: ShapeSketch(line)) == "line")
    }

    @Test(arguments: seeds) func roundedCornersCountOnce(seed: UInt64) {
        var hand = Hand(seed)
        let corners = points(
            (12, 0),
            (188, 0),
            (200, 12),
            (200, 138),
            (188, 150),
            (12, 150),
            (0, 138),
            (0, 12),
            (12, 0)
        )
        #expect(kind(of: ShapeSketch(hand.draw(corners))) == "rectangle")
    }

    /// Between a diamond, a circle, and a square. Someone who draws quickly makes bent sides and round corners.
    @Test func bentSidesAreStillSides() {
        func sketch(_ roundness: Double) -> String {
            let outline = (0...120).map { step in
                let angle = Double(step) / 120 * 2 * .pi
                func side(_ value: Double) -> Double {
                    value.sign == .minus ? -pow(-value, 2 / roundness) : pow(value, 2 / roundness)
                }
                return PagePoint(x: 100 * side(cos(angle)), y: 80 * side(sin(angle)))
            }
            return kind(of: ShapeSketch(outline))
        }
        for roundness in [0.8, 1, 1.4] { #expect(sketch(roundness) == "diamond") }
        for roundness in [1.7, 2, 2.8] { #expect(sketch(roundness) == "ellipse") }
        for roundness in [4.6, 6, 20] { #expect(sketch(roundness) == "rectangle") }
    }

    /// Whatever someone draws, a shape is where the stroke was.
    @Test(arguments: UInt64(1)...300) func aShapeStaysWhereItWasDrawn(seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        let waves = (1...4).map { wave in
            (Double(wave), Double.random(in: 0...0.35, using: &random), Double.random(in: 0...6, using: &random))
        }
        let blob = (0...120).map { step in
            let angle = Double(step) / 120 * 2 * .pi
            let radius = 100 * waves.reduce(1) { $0 + $1.1 * sin($1.0 * angle + $1.2) }
            return PagePoint(x: 300 + cos(angle) * radius, y: 300 + sin(angle) * radius)
        }
        guard case .shape(_, let frame, let rotation)? = ShapeSketch(blob), rotation == 0 else { return }
        let bounds = PageRect(around: blob[0], blob)
        #expect(abs(frame.x - bounds.x) < bounds.width * 0.15 && abs(frame.y - bounds.y) < bounds.height * 0.15)
        #expect(abs(frame.width - bounds.width) < bounds.width * 0.15)
        #expect(abs(frame.height - bounds.height) < bounds.height * 0.15)
    }

    /// Writing must not turn into shapes, and unclear sketches are left alone.
    @Test func otherStrokesAreNothing() {
        let wave = (0...60).map { PagePoint(x: Double($0) * 4, y: sin(Double($0) / 4) * 40) }
        let spiral = (0...200).map { step in
            let angle = Double(step) / 12
            return PagePoint(x: cos(angle) * angle * 6, y: sin(angle) * angle * 6)
        }
        let star = (0...10).map { step in
            let (angle, radius) = (Double(step) * .pi / 5, step.isMultiple(of: 2) ? 100.0 : 38)
            return PagePoint(x: cos(angle) * radius, y: sin(angle) * radius)
        }
        let strokes = [
            [], points((10, 10)), points((10, 10), (10, 10)), points((0, 0), (5, 0), (5, 5), (0, 5), (0, 0)), wave,
            spiral, star, points((0, 0), (200, 0), (200, 120)), points((0, 0), (200, 0), (0, 0)),
            points((0, 0), (200, 0), (200, 5), (0, 5), (0, 0)),
            points((0, 0), (200, 0), (120, 60), (200, 160), (60, 100), (0, 0)),
            points((0, 0), (200, 0), (140, 0), (200, 0)),
        ]
        for stroke in strokes {
            #expect(kind(of: ShapeSketch(stroke)) == "nothing", "\(stroke.prefix(3))")
        }
    }
}
