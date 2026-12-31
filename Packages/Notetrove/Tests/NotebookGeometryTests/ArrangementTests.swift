import NotebookFormat
import TestSupport
import Testing

@testable import NotebookGeometry

@Suite struct ArrangementTests {
    private let boxes = [
        PageRect(x: 0, y: 10, width: 100, height: 40), PageRect(x: 150, y: 0, width: 50, height: 100),
        PageRect(x: 260, y: 30, width: 40, height: 20),
    ]

    @Test(arguments: [
        (ShapeAlignment.left, [0.0, -150, -260]), (.center, [100, -25, -130]), (.right, [200, 100, 0]),
        (.top, [-10, 0, -30]), (.middle, [20, 0, 10]), (.bottom, [50, 0, 50]),
    ])
    func linesUp(alignment: ShapeAlignment, distances: [Double]) {
        let page = PageRect(x: 0, y: 0, width: 600, height: 800)
        let points = boxes.distances(toAlign: alignment, in: page)
        #expect(points.map { $0.x + $0.y } == distances)
        #expect([PageRect]().distances(toAlign: alignment, in: page).isEmpty)
    }

    /// The last box goes 100 points beyond the edge.
    @Test func linesUpOnThePage() {
        let page = PageRect(x: 0, y: 0, width: 200, height: 800)
        #expect(boxes.distances(toAlign: .right, in: page).map(\.x) == [100, 0, -100])
        #expect(boxes.distances(toAlign: .right, in: nil).map(\.x) == [200, 100, 0])
        let below = PageRect(x: 0, y: 900, width: 200, height: 100)
        #expect(boxes.distances(toAlign: .right, in: below).allSatisfy { $0 == PagePoint(x: 0, y: 0) })
    }

    @Test func leavesEqualGaps() {
        // 300 wide, and 190 of it are boxes.
        #expect(boxes.distances(toDistribute: .horizontal).map(\.x) == [0, 5, 0])
        let down = [boxes[1], boxes[0], boxes[2]].distances(toDistribute: .vertical)
        // There is less room than they need, so their middles at 30, 40, and 50 count. They are right already.
        #expect(down.map(\.y) == [0, 0, 0])
        let wide = [(0.0, 10.0), (5, 10), (0, 100), (5, 100)].map { PageRect(x: $0.0, y: 0, width: $0.1, height: 9) }
        let places = zip(wide, wide.distances(toDistribute: .horizontal)).map { $0.center.x + $1.x }
        // The third one would begin at -11.7, and stays at the edge.
        #expect(zip(places, [5, 5 + 50.0 / 3, 50, 55]).allSatisfy { abs($0 - $1) < 0.001 })
        #expect([boxes[0]].distances(toDistribute: .horizontal) == [PagePoint(x: 0, y: 0)])
        #expect([PageRect]().distances(toDistribute: .vertical).isEmpty)
    }
}

@Suite struct GuidesTests {
    private func box(_ x: Double, _ y: Double, _ width: Double = 100, _ height: Double = 60) -> PageRect {
        PageRect(x: x, y: y, width: width, height: height)
    }

    private func line(_ x: Double, _ y: Double, _ otherX: Double, _ otherY: Double) -> Guides.Line {
        Guides.Line(start: PagePoint(x: x, y: y), end: PagePoint(x: otherX, y: otherY))
    }

    @Test func edgesAndMiddlesLineUp() {
        let guides = Guides([box(100, 100)])
        // Below the other one, and four points too far to the right.
        let snap = guides.snap(box(104, 300), reach: 6)
        #expect(snap.distance == PagePoint(x: -4, y: 0))
        #expect(snap.lines == [line(100, 160, 100, 300), line(150, 160, 150, 300), line(200, 160, 200, 300)])
        // A smaller one, by its middle.
        let small = guides.snap(box(133, 20, 40, 40), reach: 6)
        #expect(small.distance.x == -3 && small.lines == [line(150, 60, 150, 100)])
        #expect(guides.snap(box(110, 300), reach: 6) == Guides.Snap())
    }

    @Test func worksInBothDirectionsAtOnce() {
        let guides = Guides([box(100, 100), box(400, 300)])
        let snap = guides.snap(box(103, 298), reach: 6)
        #expect(snap.distance == PagePoint(x: -3, y: 2))
        #expect(snap.lines.contains(line(100, 160, 100, 300)) && snap.lines.contains(line(200, 300, 400, 300)))
        #expect(guides.snap(box(103, 298), reach: 6, along: [.vertical]).distance == PagePoint(x: 0, y: 2))
        // The left edge can also meet a right edge.
        #expect(guides.snap(box(203, 220, 30, 30), reach: 6).distance.x == -3)
    }

    /// The line would cross the second box on its way to the first.
    @Test func linesEndAtTheNextBox() {
        let snap = Guides([box(100, 0), box(100, 100)]).snap(box(101, 300), reach: 6)
        #expect(Set(snap.lines.map(\.start.y)) == [160])
    }

    @Test func gapsCanBeEqual() {
        let guides = Guides([box(0, 0, 50, 60), box(80, 10, 50, 60)])
        let after = guides.snap(box(157, 21, 40, 20), reach: 6, along: [.horizontal])
        #expect(after.distance.x == 3 && after.lines == [line(50, 31, 80, 31), line(130, 31, 160, 31)])
        let before = guides.snap(box(-72, 21, 40, 20), reach: 6, along: [.horizontal])
        #expect(before.distance.x == 2 && before.lines == [line(-30, 31, 0, 31), line(50, 31, 80, 31)])
        let between = guides.snap(box(58, 21, 10, 20), reach: 6, along: [.horizontal])
        #expect(between.distance.x == 2 && between.lines == [line(50, 31, 60, 31), line(70, 31, 80, 31)])
        let full = Guides([box(0, 0, 50, 60), box(80, 10, 50, 60), box(170, 0, 90, 60)])
        #expect(full.snap(box(157, 21, 40, 20), reach: 6, along: [.horizontal]).lines.isEmpty)
        // The gap is between the first and the last one, although another one begins later than the first.
        let nested = Guides([box(0, 0, 70), box(20, 0, 20), box(80, 0, 20)])
        #expect(nested.snap(box(112, 0, 40), reach: 6, along: [.horizontal]).distance.x == -2)
        #expect(nested.snap(box(140, 0, 33), reach: 6, along: [.horizontal]) == Guides.Snap())
        // The small box is in the way of a gap as wide as the one between the others.
        let crowded = Guides([box(0, 0, 50), box(80, 0, 50), box(140, 0, 8)])
        #expect(crowded.snap(box(159.5, 21, 40, 20), reach: 1, along: [.horizontal]) == Guides.Snap())
        #expect(crowded.snap(box(157, 21, 40, 20), reach: 2, along: [.horizontal]).distance.x == 1)
        // Boxes that overlap have no gap, and those in another row don't count.
        #expect(
            Guides([box(0, 0), box(50, 0)]).snap(box(200, 20, 30, 20), reach: 6, along: [.horizontal]).lines.isEmpty
        )
        #expect(guides.snap(box(157, 500, 40, 20), reach: 6, along: [.horizontal]) == Guides.Snap())
    }

    /// Whatever it finds is within reach, and the box really lines up then.
    @Test(arguments: UInt64(1)...60) func staysWithinReach(seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        func number(_ range: ClosedRange<Double>) -> Double { .random(in: range, using: &random).rounded() }
        let boxes = (0..<8).map { _ in box(number(0...600), number(0...600), number(20...120), number(20...120)) }
        let own = box(number(0...600), number(0...600), number(20...120), number(20...120))
        let guides = Guides(boxes)
        let snap = guides.snap(own, reach: 6)
        #expect(abs(snap.distance.x) <= 6 && abs(snap.distance.y) <= 6)
        let place = box(own.x + snap.distance.x, own.y + snap.distance.y, own.width, own.height)
        let again = guides.snap(place, reach: 6)
        #expect(abs(again.distance.x) < 0.01 && abs(again.distance.y) < 0.01)
        #expect(Set(again.lines) == Set(snap.lines))
        #expect(snap.lines.allSatisfy { $0.start.x == $0.end.x || $0.start.y == $0.end.y })
    }
}

@Suite struct GroupTraceTests {
    private let shape = PageShape(
        kind: .rectangle(radius: 0),
        frame: PageRect(x: 0, y: 0, width: 100, height: 60),
        stroke: LineStyle(color: .black, width: 2)
    )

    private func group(_ members: JSONValue...) throws -> PageItem {
        try #require(PageItem(PageGroup.json(members: members)))
    }

    private func ink() throws -> JSONValue {
        let points = [StrokePoint(x: 200, y: 20, width: 4), StrokePoint(x: 260, y: 20, width: 4)]
        let stroke = try #require(Stroke(id: StrokeID(value: 1), ink: .pen, color: .black, points: points))
        return ["type": "ink", "id": .string(ItemID().description), "strokes": [.object(stroke.fields)]]
    }

    @Test func aGroupIsAllOfItsMembers() throws {
        let line = PageConnector(
            from: PagePoint(x: 100, y: 30),
            to: PagePoint(x: 190, y: 30),
            stroke: LineStyle(color: .black, width: 2)
        )
        let item = try group(.object(shape.fields), .object(line.fields), ink())
        let trace = ItemTrace(item)
        func touches(_ x: Double, _ y: Double) -> Bool {
            trace.isTouched(from: PagePoint(x: x, y: y), to: PagePoint(x: x, y: y), radius: 2)
        }
        #expect(touches(0, 30) && touches(150, 30) && touches(230, 22) && !touches(150, 60))
        #expect(trace.contains(PagePoint(x: 50, y: 30)) && !trace.contains(PagePoint(x: 150, y: 30)))
        #expect(item.bounds == PageRect(x: -1, y: -1, width: 263, height: 62))
        #expect(item.outlineBounds == shape.frame && PageItem.connector(line).outlineBounds == nil)
        let around = PageShape(kind: .ellipse, frame: PageRect(x: -300, y: -300, width: 900, height: 700), stroke: nil)
        #expect(ItemTrace(around).contains(trace) && !trace.contains(ItemTrace(around)))
        #expect(trace.isMostly(in: Region(lasso: PageRect(x: -9, y: -9, width: 300, height: 90).corners)))
        #expect(!trace.isMostly(in: Region(lasso: PageRect(x: 190, y: -9, width: 90, height: 90).corners)))
    }

    @Test func aCanvasIsAsLargeAsWhatIsOnIt() throws {
        let frame = PageRect(x: -900, y: -700, width: 100, height: 60)
        let box = PageShape(kind: .ellipse, frame: frame, stroke: nil)
        let future: JSONValue = ["type": "future", "id": .string(ItemID().description), "frame": [300, 0, 50, 50]]
        var turned = try #require(
            Stroke(
                id: StrokeID(value: 2),
                ink: .pen,
                color: .black,
                points: [StrokePoint(x: 0, y: 0, width: 2), StrokePoint(x: 40, y: 0, width: 2)]
            )
        )
        turned.transform = PageTransform(a: 0, b: 1, c: -1, d: 0, e: 10, f: 500)
        let layer: JSONValue = [
            "type": "ink", "id": .string(ItemID().description), "strokes": [.object(turned.fields)],
        ]
        func extent(_ items: JSONValue...) -> PageRect? { Page(canvas: PageID(), items: items).contents.extent }
        #expect(extent() == nil && extent(["type": "ink", "id": .string(ItemID().description), "strokes": []]) == nil)
        #expect(extent(.object(box.fields)) == frame && extent(layer) == PageRect(x: 9, y: 499, width: 2, height: 42))
        #expect(extent(PageGroup.json(members: [.object(box.fields), try ink()]), future)?.width == 1250)
    }

    @Test func somethingUnknownIsNowhere() throws {
        let item = try group(["type": "future", "id": .string(ItemID().description)])
        #expect(item.bounds == nil && !ItemTrace(item).contains(PagePoint(x: 0, y: 0)))
    }
}
