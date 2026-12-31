import NotebookFormat
import Testing

@testable import NotebookGeometry

private let frame = PageRect(x: 100, y: 100, width: 80, height: 40)

private func shape(_ kind: PageShape.Kind = .rectangle(radius: 0), rotation: Double = 0, width: Double? = 2)
    -> PageShape
{
    var shape = PageShape(
        kind: kind,
        frame: frame,
        stroke: width.map { LineStyle(color: .black, width: $0) }
    )
    shape.rotation = rotation
    return shape
}

private func isClose(_ one: PagePoint, _ two: PagePoint) -> Bool { one.distance(to: two) < 0.001 }

@Suite struct ItemTraceTests {
    @Test func aPointCanTouchTheLine() {
        let trace = ItemTrace(shape())
        #expect(trace.isTouched(at: PagePoint(x: 95, y: 120), radius: 4))
        #expect(!trace.isTouched(at: PagePoint(x: 94, y: 120), radius: 4))
        #expect(!trace.isTouched(at: PagePoint(x: 140, y: 120), radius: 4))
        #expect(trace.isTouched(from: PagePoint(x: 140, y: 120), to: PagePoint(x: 300, y: 120), radius: 4))
        #expect(!ItemTrace(shape(width: nil)).isTouched(at: PagePoint(x: 95, y: 120), radius: 4))
        #expect(trace.contains(PagePoint(x: 140, y: 120)) && !trace.contains(PagePoint(x: 90, y: 120)))
    }

    @Test func anOpenLineContainsNothing() {
        let line = PageShape.Kind.polyline([
            PagePoint(x: 0, y: 1), PagePoint(x: 0.5, y: 0), PagePoint(x: 1, y: 1),
        ])
        let trace = ItemTrace(shape(line))
        #expect(!trace.contains(PagePoint(x: 140, y: 120)))
        #expect(!trace.isTouched(at: PagePoint(x: 140, y: 140), radius: 2))
        #expect(trace.isTouched(at: PagePoint(x: 140, y: 100), radius: 2))
    }

    @Test func turnedShapesAreWhereTheyAreDrawn() {
        let trace = ItemTrace(shape(rotation: 90))
        #expect(trace.contains(PagePoint(x: 140, y: 85)) && !trace.contains(PagePoint(x: 105, y: 120)))
    }

    @Test func aConnectorIsOnlyItsLine() {
        let line = PageConnector(
            from: PagePoint(x: 0, y: 0),
            to: PagePoint(x: 100, y: 0),
            stroke: LineStyle(color: .black, width: 4)
        )
        let trace = ItemTrace(line)
        #expect(trace.isTouched(at: PagePoint(x: 50, y: 5), radius: 3))
        #expect(!trace.isTouched(at: PagePoint(x: 50, y: 6), radius: 3))
        #expect(!trace.contains(PagePoint(x: 50, y: 0)))
    }

    @Test func containsStrokesAndShapesCompletely() throws {
        let trace = ItemTrace(shape(.ellipse))
        func stroke(from: PagePoint, to: PagePoint, width: Double = 1) throws -> StrokeTrace {
            let points = [from, to].map { StrokePoint(x: $0.x, y: $0.y, width: width) }
            return StrokeTrace(try #require(Stroke(id: StrokeID(value: 1), ink: .pen, color: .black, points: points)))
        }
        #expect(trace.contains(try stroke(from: PagePoint(x: 120, y: 120), to: PagePoint(x: 160, y: 120))))
        #expect(!trace.contains(try stroke(from: PagePoint(x: 120, y: 120), to: PagePoint(x: 190, y: 120))))
        // Its middle is inside, and its ink sticks out.
        let wide = try stroke(from: PagePoint(x: 130, y: 104), to: PagePoint(x: 150, y: 104), width: 20)
        #expect(!trace.contains(wide))
        var inner = shape()
        inner.frame = PageRect(x: 130, y: 115, width: 20, height: 10)
        #expect(trace.contains(ItemTrace(inner)) && !ItemTrace(inner).contains(trace))
        var line = shape(.polyline([PagePoint(x: 0, y: 0.5), PagePoint(x: 1, y: 0.5)]))
        line.frame = PageRect(x: 120, y: 115, width: 40, height: 10)
        #expect(trace.contains(ItemTrace(line)))
        line.frame.width = 80
        #expect(!trace.contains(ItemTrace(line)))
        // Its line sticks out, and nothing else.
        line.frame = PageRect(x: 120, y: 104, width: 40, height: 0)
        #expect(trace.contains(ItemTrace(line)))
        line.stroke?.width = 20
        #expect(!trace.contains(ItemTrace(line)))
        // The corners are in the arms of a U, and the middle is in its opening.
        let corners = [(0, 0), (0.3, 0), (0.3, 0.7), (0.7, 0.7), (0.7, 0), (1, 0), (1, 1), (0, 1)]
        var open = shape(.polygon(corners.map(PagePoint.init)))
        open.frame = PageRect(x: 100, y: 100, width: 200, height: 100)
        inner.frame = PageRect(x: 120, y: 120, width: 160, height: 20)
        #expect(!ItemTrace(open).contains(ItemTrace(inner)))
        // It leaves the shape only between a quarter and the middle of its way.
        line.frame = PageRect(x: 145, y: 120, width: 145, height: 10)
        #expect(!ItemTrace(open).contains(ItemTrace(line)))
    }

    @Test func aLassoEnclosesMostOfAShape() {
        let trace = ItemTrace(shape())
        func region(to right: Double) -> Region {
            Region(lasso: PageRect(x: 90, y: 90, width: right - 90, height: 60).corners)
        }
        #expect(trace.isMostly(in: region(to: 190)) && !trace.isMostly(in: region(to: 120)))
        // The middle of both long sides, and nothing else.
        let strip = Region(lasso: PageRect(x: 135, y: 90, width: 10, height: 60).corners)
        #expect(!trace.isMostly(in: strip))
    }
}

@Suite struct ResizingTests {
    private func handle(_ x: Double, _ y: Double) -> ResizeHandle {
        ResizeHandle(position: PagePoint(x: x, y: y))
    }

    @Test func thereAreEightHandles() {
        #expect(ResizeHandle.all.count == 8)
        #expect(ResizeHandle.all.count(where: \.isCorner) == 4)
        #expect(shape().place(of: handle(1, 0.5)) == PagePoint(x: 180, y: 120))
    }

    @Test(arguments: [
        (1.0, 1.0, PageRect(x: 100, y: 100, width: 100, height: 50)),
        (0, 0, PageRect(x: 200, y: 150, width: 8, height: 8)),
        (1, 0.5, PageRect(x: 100, y: 100, width: 100, height: 40)),
        (0.5, 1, PageRect(x: 100, y: 100, width: 80, height: 50)),
    ])
    func theOtherSideStays(x: Double, y: Double, expected: PageRect) {
        let new = shape().resized(moving: handle(x, y), to: PagePoint(x: 200, y: 150)).frame
        if x == 0 {
            // It can't be turned inside out.
            #expect(new == PageRect(x: 172, y: 132, width: 8, height: 8))
        } else {
            #expect(new == expected)
        }
    }

    @Test func canKeepItsProportions() {
        let larger = shape().scaled(by: 2, holding: handle(1, 1))
        #expect(larger.frame == PageRect(x: 100, y: 100, width: 160, height: 80))
        let smaller = shape().scaled(by: 0.5, holding: handle(0, 0))
        #expect(smaller.frame == PageRect(x: 140, y: 120, width: 40, height: 20))
        #expect(shape().scaled(by: 0, holding: handle(1, 1)).frame == PageRect(x: 100, y: 100, width: 8, height: 4))
        let turned = shape(rotation: 30)
        let new = turned.scaled(by: 1.5, holding: handle(1, 0))
        #expect(isClose(new.place(of: handle(0, 1)), turned.place(of: handle(0, 1))))
        #expect(new.rotation == 30)
    }

    @Test func knowsTheCornerNextToThePen() {
        #expect(zip(shape().corners, [100, 180, 180, 100]).allSatisfy { $0.x == $1 })
        #expect(shape().nearestCorner(to: PagePoint(x: 178, y: 90)) == handle(1, 0))
        #expect(shape().nearestCorner(to: PagePoint(x: 90, y: 150)) == handle(0, 1))
        #expect(shape(rotation: 180).nearestCorner(to: PagePoint(x: 178, y: 90)) == handle(0, 1))
    }

    @Test func aTurnedShapeKeepsItsOppositeCorner() {
        let turned = shape(rotation: 30)
        let corner = turned.place(of: handle(0, 0))
        let goal = PagePoint(x: 230, y: 190)
        let new = turned.resized(moving: handle(1, 1), to: goal)
        #expect(isClose(new.place(of: handle(0, 0)), corner))
        #expect(isClose(new.place(of: handle(1, 1)), goal))
        #expect(new.rotation == 30)
    }
}

extension ItemTrace {
    fileprivate func isTouched(at point: PagePoint, radius: Double) -> Bool {
        isTouched(from: point, to: point, radius: radius)
    }
}
