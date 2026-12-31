public import NotebookFormat

/// An area enclosed by straight lines.
public struct Region: Sendable {
    private let outlines: [[PagePoint]]
    private let usesEvenOddRule: Bool
    public let bounds: PageRect?

    /// The area inside a line that someone has drawn. It is closed, and an area enclosed twice counts as inside.
    public init(lasso points: [PagePoint]) {
        self.init(outlines: [points], usesEvenOddRule: false)
    }

    init(_ mask: StrokeMask) {
        self.init(outlines: mask.path.flattened, usesEvenOddRule: mask.usesEvenOddRule)
    }

    /// The area inside a path.
    public init(_ path: PathData) {
        self.init(outlines: path.flattened, usesEvenOddRule: false)
    }

    private init(outlines: [[PagePoint]], usesEvenOddRule: Bool) {
        self.outlines = outlines
        self.usesEvenOddRule = usesEvenOddRule
        bounds = PageRect(around: outlines.flatMap(\.self))
    }

    public func contains(_ point: PagePoint) -> Bool {
        let windings = outlines.reduce(0) { $0 + Self.windings(of: $1, around: point) }
        return usesEvenOddRule ? !windings.isMultiple(of: 2) : windings != 0
    }

    /// How often an outline goes around a point. Counterclockwise turns are negative.
    private static func windings(of outline: [PagePoint], around point: PagePoint) -> Int {
        var windings = 0
        for (start, end) in zip(outline, outline.dropFirst() + outline.prefix(1)) {
            let side = (end - start).cross(point - start)
            if start.y <= point.y, end.y > point.y, side > 0 {
                windings += 1
            } else if start.y > point.y, end.y <= point.y, side < 0 {
                windings -= 1
            }
        }
        return windings
    }
}

extension PathData {
    private static let stepsPerCurve = 12

    /// The parts of the path as points with straight lines between them. A closed part doesn't repeat its start.
    var flattened: [[PagePoint]] {
        var outlines: [[PagePoint]] = []
        var current: [PagePoint] = []
        for element in elements {
            switch element {
            case .move(let point):
                outlines.append(current)
                current = [point]
            case .line(let point): current.append(point)
            case .quadratic(let control, let end): current += Self.curve(current.suffix(1) + [control, end])
            case .cubic(let first, let second, let end):
                current += Self.curve(current.suffix(1) + [first, second, end])
            case .close:
                outlines.append(current)
                current = Array(current.prefix(1))
            }
        }
        return (outlines + [current]).filter { !$0.isEmpty }
    }

    /// Points on a Bézier curve, without its start.
    private static func curve(_ controls: [PagePoint]) -> [PagePoint] {
        (1...stepsPerCurve).map { step in
            let position = Double(step) / Double(stepsPerCurve)
            var points = controls
            while points.count > 1 {
                points = zip(points, points.dropFirst()).map { $0 * (1 - position) + $1 * position }
            }
            return points[0]
        }
    }
}
