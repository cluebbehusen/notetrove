import Foundation
public import NotebookFormat

/// What is drawn of a connector: its line, and a head at one or both ends.
public struct ConnectorOutline: Hashable, Sendable {
    public struct Head: Hashable, Sendable {
        public let path: PathData
        public let isFilled: Bool
    }

    /// Ends before a filled head, so that it doesn't blunt the tip.
    public let line: PathData
    public let heads: [Head]

    public init(_ connector: PageConnector) {
        let points = connector.path.points
        let size = 4 + 2.4 * connector.stroke.width
        let ends = [
            End(connector.end, of: points.reversed(), isLast: true),
            End(connector.start, of: points, isLast: false),
        ].compactMap(\.self)
        heads = ends.map { $0.head(size: size) }
        line = ends.reduce(connector.path) { path, end in
            path.moving(end.tip, by: end.direction * -(end.length(size: size) * 0.8), isLast: end.isLast)
        }
    }
}

/// A head that points away from the line.
private struct End {
    let kind: PageConnector.Head
    /// Whether it is where the path ends.
    let isLast: Bool
    let tip: PagePoint
    /// With a length of 1.
    let direction: PagePoint
    /// By how much the line can be made shorter without turning around.
    private let room: Double

    /// The first of the points is the tip. `nil` if there is no head, or if the line has no direction.
    init?(_ kind: PageConnector.Head, of points: [PagePoint], isLast: Bool) {
        guard kind != .none, let tip = points.first,
            let inner = points.first(where: { $0.distance(to: tip) > 0.001 })
        else { return nil }
        self.kind = kind
        self.isLast = isLast
        self.tip = tip
        let distance = tip.distance(to: inner)
        direction = (tip - inner) * (1 / distance)
        let length = zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        room = min(distance, length / 2)
    }

    /// How much of the line a filled head covers.
    func length(size: Double) -> Double {
        let length: Double =
            switch kind {
            case .triangle: size
            case .diamond: 1.2 * size
            case .circle: 0.7 * size
            case .none, .arrow, .bar: 0
            }
        return length * 0.8 < room ? length : 0
    }

    func head(size: Double) -> ConnectorOutline.Head {
        func point(_ back: Double, _ side: Double) -> PagePoint {
            let across = PagePoint(x: -direction.y, y: direction.x)
            return tip - direction * (back * size) + across * (side * size)
        }
        switch kind {
        case .triangle:
            return .init(path: .polygon([tip, point(1, 0.42), point(1, -0.42)]), isFilled: true)
        case .diamond:
            return .init(path: .polygon([tip, point(0.6, 0.4), point(1.2, 0), point(0.6, -0.4)]), isFilled: true)
        case .circle:
            let (center, radius) = (point(0.35, 0), 0.35 * size)
            let frame = PageRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
            return .init(path: .ellipse(in: frame), isFilled: true)
        case .bar:
            return .init(path: .polygon([point(0, 0.5), point(0, -0.5)], isClosed: false), isFilled: false)
        case .arrow, .none:
            return .init(path: .polygon([point(1, 0.5), tip, point(1, -0.5)], isClosed: false), isFilled: false)
        }
    }
}

extension PathData {
    /// Moves the first or the last point of the path.
    fileprivate func moving(_ end: PagePoint, by distance: PagePoint, isLast: Bool) -> PathData {
        var elements = elements
        let index = isLast ? elements.count - 1 : 0
        elements[index] = elements[index].ending(at: end + distance)
        return PathData(elements)
    }
}

extension PageConnector {
    /// The boxes around the parts of its line.
    public var sideBoxes: [PageRect] {
        path.sides.map { PageRect(around: $0.start, [$0.end], margin: stroke.width / 2) }
    }

    /// The box around everything that is drawn.
    public var bounds: PageRect {
        let outline = ConnectorOutline(self)
        let points = outline.line.points + outline.heads.flatMap(\.path.points)
        let box = PageRect(around: points[0], points, margin: stroke.width / 2)
        return label?.bounds.map(box.union) ?? box
    }
}

extension ItemText {
    /// The box around the lines, with room for the tallest letters. `nil` if there are none.
    public var bounds: PageRect? {
        let boxes = lines.map { line in
            let size = line.size ?? size
            let marker = line.marker.map { 6 + 1.5 * size * Double($0.count) } ?? 0
            return PageRect(
                x: line.x - marker - size / 2,
                y: line.baseline - 1.2 * size,
                width: line.width + marker + size,
                height: 1.7 * size
            )
        }
        return PageRect(around: boxes.flatMap(\.corners))
    }
}
