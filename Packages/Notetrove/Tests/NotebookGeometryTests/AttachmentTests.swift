import NotebookFormat
import Testing

@testable import NotebookGeometry

@Suite struct AttachmentTests {
    private func shape(
        _ kind: PageShape.Kind = .rectangle(radius: 0),
        width: Double = 100,
        height: Double = 60,
        rotation: Double = 0
    ) -> PageShape {
        let frame = PageRect(x: 100, y: 100, width: width, height: height)
        var shape = PageShape(kind: kind, frame: frame, stroke: LineStyle(color: .black, width: 2))
        shape.rotation = rotation
        return shape
    }

    private func attach(
        _ shape: PageShape,
        _ x: Double,
        _ y: Double,
        from other: PagePoint = PagePoint(x: 400, y: 130)
    ) -> AttachmentPoint? {
        shape.attachment(near: PagePoint(x: x, y: y), from: other, reach: 10)
    }

    @Test func nearTheMiddleOfASideItIsTheMiddle() {
        #expect(attach(shape(), 205, 138)?.position == PagePoint(x: 1, y: 0.5))
        #expect(attach(shape(), 158, 95)?.position == PagePoint(x: 0.5, y: 0))
        #expect(attach(shape(), 95, 125)?.point == PagePoint(x: 100, y: 130))
        #expect(attach(shape(), 150, 166)?.direction == PagePoint(x: 0, y: 1))
    }

    @Test func elsewhereItIsWhereTheLineEnds() throws {
        let corner = try #require(attach(shape(), 115, 95))
        #expect(corner.position == PagePoint(x: 0.15, y: 0) && corner.point == PagePoint(x: 115, y: 100))
        #expect(attach(shape(), 212, 130) == nil)
        #expect(attach(shape(), 150, 300) == nil)
    }

    /// Someone who draws a line into a box means the box, and not a place in it.
    @Test func insideItIsTheSideThatTheLineComesFrom() {
        #expect(attach(shape(), 150, 130)?.position == PagePoint(x: 1, y: 0.5))
        #expect(attach(shape(), 140, 130, from: PagePoint(x: 150, y: 500))?.position == PagePoint(x: 0.5, y: 1))
    }

    @Test func liesOnTheOutlineOfEveryShape() throws {
        let kinds: [PageShape.Kind] = [
            .ellipse, .diamond, .triangle, .polygon([(0, 0), (1, 0.2), (0.8, 1), (0.1, 0.9)].map(PagePoint.init)),
        ]
        for kind in kinds {
            for (x, y) in [(150.0, 98.0), (177, 128), (150, 158), (118, 130)] {
                let shape = shape(kind)
                let attachment = try #require(attach(shape, x, y))
                #expect(ItemTrace(shape).isTouched(from: attachment.point, to: attachment.point, radius: 0.5))
            }
        }
        #expect(attach(shape(.triangle), 180, 130)?.position == PagePoint(x: 0.75, y: 0.5))
    }

    @Test func turnsWithTheShape() throws {
        let turned = shape(rotation: 90)
        // What was on the right is below now.
        let below = turned.attachment(at: PagePoint(x: 1, y: 0.5))
        #expect(below.point.distance(to: PagePoint(x: 150, y: 180)) < 0.001)
        #expect(below.direction == PagePoint(x: 0, y: 1))
        #expect(try #require(attach(turned, 150, 184)).position.distance(to: PagePoint(x: 1, y: 0.5)) < 0.001)
        #expect(shape(rotation: 180).attachment(at: PagePoint(x: 1, y: 0.5)).direction == PagePoint(x: -1, y: 0))
    }

    /// Other software can write shapes that are only a line, or that lie beside their center.
    @Test func unusualShapesHavePlacesToo() {
        #expect(attach(shape(width: 0), 100, 130)?.position.x == 0.5)
        let corner = PageShape.Kind.polygon([(0, 0), (0.2, 0), (0, 0.2)].map(PagePoint.init))
        #expect(attach(shape(corner), 104, 103) != nil)
        // The middle of a frame around a diagonal line isn't on it.
        let diagonal = shape(.polyline([PagePoint(x: 0, y: 0), PagePoint(x: 1, y: 1)]), height: 100)
        #expect(attach(diagonal, 138, 130)?.position == PagePoint(x: 0.34, y: 0.34))
    }
}
