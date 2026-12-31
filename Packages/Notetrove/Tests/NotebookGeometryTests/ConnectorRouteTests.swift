import NotebookFormat
import TestSupport
import Testing

@testable import NotebookGeometry

@Suite struct ConnectorRouteTests {
    private static let style = LineStyle(color: .black, width: 2)
    private static let (right, left, top, bottom) = (
        PagePoint(x: 1, y: 0.5), PagePoint(x: 0, y: 0.5), PagePoint(x: 0.5, y: 0), PagePoint(x: 0.5, y: 1)
    )

    private func box(_ x: Double, _ y: Double, width: Double = 100, height: Double = 60) -> PageShape {
        PageShape(
            kind: .rectangle(radius: 0),
            frame: PageRect(x: x, y: y, width: width, height: height),
            stroke: Self.style
        )
    }

    private func connect(
        _ first: PageShape,
        _ from: PagePoint,
        _ second: PageShape,
        _ to: PagePoint,
        _ route: PageConnector.Route
    ) -> PageConnector {
        var connector = PageConnector(from: PagePoint(x: 0, y: 0), to: PagePoint(x: 1, y: 1), stroke: Self.style)
        connector.from = .attached(first.id, at: from)
        connector.to = .attached(second.id, at: to)
        connector.route = route
        return connector.routed(among: [first.id: first, second.id: second])
    }

    @Test func straightLinesGoFromPlaceToPlace() {
        let connector = connect(box(0, 0), Self.right, box(300, 100), Self.left, .straight)
        #expect(connector.path.text == "M100 30L300 130")
    }

    @Test func anEndWithoutItsShapeStays() {
        var connector = PageConnector(from: PagePoint(x: 5, y: 6), to: PagePoint(x: 70, y: 80), stroke: Self.style)
        let box = box(200, 200)
        connector.from = .attached(ItemID(), at: Self.right)
        connector.to = .attached(box.id, at: Self.top)
        #expect(connector.routed(among: [box.id: box]).path.text == "M5 6L250 200")
    }

    @Test func rightAnglesTakeFewTurns() {
        let first = box(0, 0)
        #expect(connect(first, Self.right, box(300, 0), Self.left, .orthogonal).path.text == "M100 30L300 30")
        // The turns are halfway between.
        let below = connect(first, Self.right, box(300, 100), Self.left, .orthogonal)
        #expect(below.path.text == "M100 30L200 30L200 130L300 130")
        #expect(below.sideBoxes[1] == PageRect(x: 199, y: 29, width: 2, height: 102) && below.sideBoxes.count == 3)
        #expect(connect(first, Self.bottom, box(300, 200), Self.left, .orthogonal).path.text == "M50 60L50 230L300 230")
        // The way leaves on the far side and goes around both.
        let around = connect(first, Self.left, box(300, 0), Self.right, .orthogonal)
        #expect(around.path.points.count == 6)
    }

    /// There is hardly any room between the boxes.
    @Test func narrowGapsAreNoProblem() {
        for gap in [40.0, 20, 10, 5, 1] {
            let connector = connect(box(0, 0), Self.right, box(100 + gap, 0), Self.left, .orthogonal)
            #expect(
                connector.path == .polygon([PagePoint(x: 100, y: 30), PagePoint(x: 100 + gap, y: 30)], isClosed: false)
            )
        }
    }

    @Test func freeEndsGoAnyWay() {
        var connector = PageConnector(from: PagePoint(x: 0, y: 0), to: PagePoint(x: 100, y: 50), stroke: Self.style)
        connector.route = .orthogonal
        #expect(connector.routed(among: [:]).path.points.count == 3)
        connector.to = .free(PagePoint(x: 100, y: 0))
        #expect(connector.routed(among: [:]).path.text == "M0 0L100 0")
        connector.to = connector.from
        #expect(connector.routed(among: [:]).path.text == "M0 0L0 0")
    }

    @Test func curvesLeaveInTheDirectionOfTheirSide() {
        let connector = connect(box(0, 0), Self.right, box(300, 100), Self.top, .curve)
        guard case .cubic(let first, let second, let end) = connector.path.elements[1] else {
            Issue.record("not a curve")
            return
        }
        #expect(first.y == 30 && first.x > 130 && second.x == 350 && second.y < 70)
        #expect(end == PagePoint(x: 350, y: 100))
        var free = connector
        free.from = .free(PagePoint(x: 0, y: 0))
        free.to = .free(PagePoint(x: 90, y: 0))
        #expect(free.routed(among: [:]).path.text == "M0 0C30 0 60 0 90 0")
    }

    @Test(arguments: PageConnector.Route.allCases) func passesThroughItsBends(route: PageConnector.Route) throws {
        let fields: JSONObject = [
            "type": "connector", "id": .string(ItemID().description), "from": ["point": [0, 0]],
            "to": ["point": [300, 0]], "bends": [[100, 80], [200, -50]], "path": "M0 0L300 0",
            "stroke": ["color": "#000000FF", "width": 1], "route": .string(route.rawValue),
        ]
        guard case .connector(let connector)? = PageItem(.object(fields)) else {
            Issue.record("not a connector")
            return
        }
        let sides = connector.routed(among: [:]).path.sides
        for bend in [PagePoint(x: 100, y: 80), PagePoint(x: 200, y: -50)] {
            #expect(sides.contains { $0.distance(to: bend) < 0.001 })
        }
    }

    /// Wherever two boxes are, the line leaves both at a right angle and doesn't cross them.
    @Test(arguments: UInt64(1)...150) func neverCrossesItsShapes(seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        func number(_ range: ClosedRange<Double>) -> Double { .random(in: range, using: &random).rounded() }
        let first = box(300, 300, width: number(20...200), height: number(20...200))
        var second = first
        while second.id == first.id || !isApart(first.frame, second.frame) {
            second = box(number(0...800), number(0...800), width: number(20...200), height: number(20...200))
        }
        let sides = [Self.right, Self.left, Self.top, Self.bottom]
        let (from, to) = (sides[Int(number(0...3))], sides[Int(number(0...3))])
        let points = connect(first, from, second, to, .orthogonal).path.points
        #expect(points.count <= 7)
        for (start, end) in zip(points, points.dropFirst()) {
            #expect(start.x == end.x || start.y == end.y)
            for frame in [first.frame, second.frame] {
                for part in 1..<20 {
                    let point = start + (end - start) * (Double(part) / 20)
                    let isInside =
                        point.x > frame.x + 0.01 && point.x < frame.x + frame.width - 0.01
                        && point.y > frame.y + 0.01 && point.y < frame.y + frame.height - 0.01
                    #expect(!isInside)
                }
            }
        }
        let leaving = (points[1] - points[0]) * (1 / points[1].distance(to: points[0]))
        #expect(leaving.distance(to: first.attachment(at: from).direction) < 0.001)
    }

    private func isApart(_ first: PageRect, _ second: PageRect) -> Bool {
        first.x + first.width + 8 < second.x || second.x + second.width + 8 < first.x
            || first.y + first.height + 8 < second.y || second.y + second.height + 8 < first.y
    }

    @Test func overlappingShapesAreStillConnected() {
        let connector = connect(box(0, 0), Self.right, box(50, 20), Self.left, .orthogonal)
        #expect(connector.path.points.first == PagePoint(x: 100, y: 30))
        #expect(connector.path.points.last == PagePoint(x: 50, y: 50))
    }
}
