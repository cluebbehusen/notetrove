import NotebookFormat
import Testing

@testable import NotebookGeometry

private func point(_ x: Double, _ y: Double) -> PagePoint {
    PagePoint(x: x, y: y)
}

/// A pen stroke through these positions, 2 points wide.
private func stroke(_ positions: (Double, Double)..., width: Double = 2) throws -> Stroke {
    let points = positions.map { StrokePoint(x: $0.0, y: $0.1, width: width) }
    return try #require(Stroke(id: StrokeID(value: 1), ink: .pen, color: .black, points: points))
}

@Suite struct CurveTests {
    /// The specification describes each part of the curve as a Bézier curve as well.
    @Test func followsTheSpecification() throws {
        let controls = [(0.0, 0.0), (30, 10), (40, 60), (90, 50)]
        let samples = StrokeTrace.samples(along: try stroke((0, 0), (30, 10), (40, 60), (90, 50)).points)
        #expect(samples.first?.position == point(0, 0))
        #expect(samples.last.map { $0.position.distance(to: point(90, 50)) < 1e-9 } == true)

        let (p0, p1, p2, p3) = (controls[0], controls[1], controls[2], controls[3])
        func bezier(_ t: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
            let start = (a + 4 * b + c) / 6
            let end = (b + 4 * c + d) / 6
            let (first, second) = ((2 * b + c) / 3, (b + 2 * c) / 3)
            let u = 1 - t
            return u * u * u * start + 3 * u * u * t * first + 3 * u * t * t * second + t * t * t * end
        }
        for step in 0...20 {
            let t = Double(step) / 20
            let expected = point(bezier(t, p0.0, p1.0, p2.0, p3.0), bezier(t, p0.1, p1.1, p2.1, p3.1))
            let nearest = zip(samples, samples.dropFirst())
                .map { Segment(start: $0.position, end: $1.position).distance(to: expected) }.min()
            #expect(try #require(nearest) < 0.2)
        }
    }

    @Test func aDotIsOneSample() throws {
        #expect(StrokeTrace.samples(along: try stroke((5, 5)).points).count == 1)
    }
}

@Suite struct EraserTests {
    @Test func itsLinesCoverTheMark() throws {
        var stroke = try stroke((0, 0), (100, 0), width: 4)
        stroke.transform = .translation(x: 10, y: 20)
        let lines = StrokeTrace(stroke).lines
        #expect(lines.first?.start == point(10, 20))
        #expect(lines.last?.end == point(110, 20))
        #expect(lines.allSatisfy { abs($0.radius - 2) < 1e-9 })
    }

    @Test func touchesWhatItsEdgeReaches() throws {
        let trace = StrokeTrace(try stroke((0, 0), (100, 0)))
        #expect(trace.isTouched(from: point(50, 5), to: point(50, 5), radius: 4))
        #expect(!trace.isTouched(from: point(50, 5.1), to: point(50, 5.1), radius: 4))
        #expect(trace.isTouched(from: point(50, 40), to: point(50, -40), radius: 1))
        #expect(!trace.isTouched(from: point(110, 40), to: point(110, -40), radius: 1))
        #expect(!trace.isTouched(from: point(500, 0), to: point(600, 0), radius: 1))
    }

    @Test func theBendOfACurveIsTouchedAndNotItsControlPoint() throws {
        let trace = StrokeTrace(try stroke((0, 0), (50, 60), (100, 0)))
        #expect(!trace.isTouched(from: point(50, 60), to: point(50, 60), radius: 5))
        #expect(trace.isTouched(from: point(50, 40), to: point(50, 40), radius: 5))
    }

    /// A marker is much thinner across than along its nib.
    @Test func aFlatNibIsOnlyTouchedWhereItsInkIs() throws {
        let points = [0, 50].map { StrokePoint(x: $0, y: 0, width: 20, height: 2, angle: .pi / 2) }
        let upright = StrokeTrace(
            try #require(Stroke(id: StrokeID(value: 1), ink: .marker, color: .black, points: points))
        )
        #expect(upright.isTouched(from: point(25, 9), to: point(25, 9), radius: 0.5))
        #expect(!upright.isTouched(from: point(25, 11), to: point(25, 11), radius: 0.5))

        let flat = points.map { StrokePoint(x: $0.x, y: 0, width: 20, height: 2) }
        let lying = StrokeTrace(try #require(Stroke(id: StrokeID(value: 1), ink: .marker, color: .black, points: flat)))
        #expect(lying.isTouched(from: point(58, 0), to: point(58, 0), radius: 0.5))
        #expect(!lying.isTouched(from: point(25, 3), to: point(25, 3), radius: 0.5))

        let swapped = points.map { StrokePoint(x: $0.x, y: 0, width: 2, height: 20) }
        let turned = StrokeTrace(
            try #require(Stroke(id: StrokeID(value: 1), ink: .marker, color: .black, points: swapped))
        )
        #expect(turned.isTouched(from: point(25, 9), to: point(25, 9), radius: 0.5))
    }

    /// Two control points in the same place still give a bend, and not a corner cut short.
    @Test func aTightBendIsFollowed() throws {
        let trace = StrokeTrace(try stroke((-300, 0), (0, 0), (0, 0), (0, 300)))
        #expect(trace.isTouched(from: point(-6.25, 6.25), to: point(-6.25, 6.25), radius: 1))
    }

    /// The eraser can leave a sliver that doesn't include the center of the stroke.
    @Test func aSliverBesideTheCenterIsStillFound() throws {
        var dot = try stroke((0, 0), width: 10)
        dot.mask = StrokeMask(path: try #require(PathData("M2 -10L10 -10L10 10L2 10Z")))
        let trace = StrokeTrace(dot)
        #expect(trace.isTouched(from: point(3.5, 0), to: point(3.5, 0), radius: 0.5))
        #expect(!trace.isTouched(from: point(-3, 0), to: point(-3, 0), radius: 0.5))
        #expect(trace.isMostly(in: Region(lasso: [point(0, -9), point(9, -9), point(9, 9), point(0, 9)])))
    }

    @Test func respectsTheTransform() throws {
        var stroke = try stroke((0, 0), (10, 0))
        stroke.transform = .turning(by: .pi / 2, scaledBy: 3, around: point(0, 0))
        let trace = StrokeTrace(stroke)
        #expect(trace.isTouched(from: point(0, 29), to: point(0, 29), radius: 0.5))
        #expect(trace.isTouched(from: point(3.4, 15), to: point(3.4, 15), radius: 0.5))
        #expect(!trace.isTouched(from: point(9, 0), to: point(9, 0), radius: 0.5))
    }

    @Test func partsThatWereErasedAreNotTouched() throws {
        var stroke = try stroke((0, 0), (50, 0), (100, 0))
        stroke.mask = StrokeMask(path: try #require(PathData("M-5 -5L40 -5L40 5L-5 5Z")))
        let trace = StrokeTrace(stroke)
        #expect(trace.isTouched(from: point(20, 0), to: point(20, 0), radius: 1))
        #expect(!trace.isTouched(from: point(80, 0), to: point(80, 0), radius: 1))
        #expect(try #require(trace.bounds).width < 50)

        stroke.mask = StrokeMask(path: try #require(PathData("M200 200L210 200L210 210Z")))
        let nothing = StrokeTrace(stroke)
        #expect(nothing.bounds == nil)
        #expect(!nothing.isTouched(from: point(20, 0), to: point(20, 0), radius: 50))
        #expect(!nothing.isMostly(in: Region(lasso: [point(-9, -9), point(200, -9), point(200, 9), point(-9, 9)])))
    }
}

@Suite struct LassoTests {
    private let square = Region(lasso: [point(0, 0), point(100, 0), point(100, 100), point(0, 100)])

    @Test func selectsStrokesThatAreMostlyInside() throws {
        #expect(StrokeTrace(try stroke((10, 10), (90, 90))).isMostly(in: square))
        #expect(StrokeTrace(try stroke((60, 50), (130, 50))).isMostly(in: square))
        #expect(!StrokeTrace(try stroke((80, 50), (130, 50))).isMostly(in: square))
        #expect(!StrokeTrace(try stroke((300, 50), (400, 50))).isMostly(in: square))
    }

    @Test func selectsDotsByTheirCenter() throws {
        #expect(StrokeTrace(try stroke((99, 50), width: 10)).isMostly(in: square))
        #expect(!StrokeTrace(try stroke((101, 50), width: 10)).isMostly(in: square))
    }

    /// A C-shaped lasso around a stroke leaves the stroke in its opening alone.
    @Test func followsItsShapeAndNotItsBox() throws {
        let shape = Region(lasso: [
            point(0, 0), point(100, 0), point(100, 20), point(20, 20), point(20, 80), point(100, 80), point(100, 100),
            point(0, 100),
        ])
        #expect(!StrokeTrace(try stroke((40, 50), (90, 50))).isMostly(in: shape))
        #expect(StrokeTrace(try stroke((5, 10), (90, 10))).isMostly(in: shape))
    }

    @Test func aLoopDrawnTwiceIsStillInside() {
        let corners = [point(0, 0), point(100, 0), point(100, 100), point(0, 100)]
        #expect(Region(lasso: corners + corners).contains(point(50, 50)))
        #expect(Region(lasso: corners.reversed()).contains(point(50, 50)))
        #expect(!Region(lasso: []).contains(point(50, 50)))
        #expect(Region(lasso: []).bounds == nil)
    }
}

@Suite struct RegionTests {
    @Test func masksFollowTheirRuleAndCurves() throws {
        let ring = "M0 0L30 0L30 30L0 30ZM10 10L20 10L20 20L10 20Z"
        let path = try #require(PathData(ring))
        #expect(Region(StrokeMask(path: path)).contains(point(15, 15)))
        #expect(!Region(StrokeMask(path: path, usesEvenOddRule: true)).contains(point(15, 15)))
        #expect(Region(StrokeMask(path: path, usesEvenOddRule: true)).contains(point(5, 5)))

        let round = Region(StrokeMask(path: try #require(PathData("M0 0Q50 100 100 0Z"))))
        #expect(round.contains(point(50, 45)))
        #expect(!round.contains(point(50, 55)))
        let cubic = Region(StrokeMask(path: try #require(PathData("M0 0C0 100 100 100 100 0Z"))))
        #expect(cubic.contains(point(50, 70)))
        #expect(!cubic.contains(point(50, 80)))
    }
}

@Suite struct VectorTests {
    @Test func measuresDistances() {
        let line = Segment(start: point(0, 0), end: point(10, 0))
        #expect(line.distance(to: point(5, 3)) == 3)
        #expect(line.distance(to: point(13, 4)) == 5)
        #expect(line.distance(to: Segment(start: point(5, -1), end: point(5, 1))) == 0)
        #expect(line.distance(to: Segment(start: point(12, 0), end: point(20, 0))) == 2)
        #expect(Segment(start: point(1, 1), end: point(1, 1)).distance(to: point(1, 3)) == 2)
    }

    @Test func combinesRectangles() {
        let one = PageRect(x: 0, y: 0, width: 10, height: 10)
        let two = PageRect(x: 5, y: 20, width: 10, height: 10)
        #expect(!one.intersects(two))
        #expect(one.union(two) == PageRect(x: 0, y: 0, width: 15, height: 30))
        #expect(two.center == point(10, 25))
    }

    @Test func combinesTransforms() {
        let turn = PageTransform.turning(by: .pi / 2, scaledBy: 2, around: point(10, 10))
        let result = turn.followed(by: .translation(x: 5, y: 0)).applied(to: point(20, 10))
        #expect(result.distance(to: point(15, 30)) < 1e-9)
        #expect(turn.applied(to: point(10, 10)).distance(to: point(10, 10)) < 1e-9)
        #expect(abs(turn.largestScale - 2) < 1e-9)
        #expect(PageTransform(a: 3, b: 0, c: 0, d: 1, e: 0, f: 0).largestScale == 3)
    }
}
