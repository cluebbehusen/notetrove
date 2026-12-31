public import NotebookFormat

/// The line of a shape or a connector where it is on the page. Used to find what a point touches or a lasso encloses.
public struct ItemTrace: Sendable {
    private let sides: [Segment]
    private let area: Region?
    private let halfWidth: Double

    public init(_ shape: PageShape) {
        let outline = shape.outline.map(shape.turn.applied)
        sides = outline.sides
        area = outline.isClosed ? Region(outline) : nil
        halfWidth = (shape.stroke?.width ?? 0) / 2
    }

    public init(_ connector: PageConnector) {
        sides = connector.path.sides
        area = nil
        halfWidth = connector.stroke.width / 2
    }

    /// The point of the line that is nearest to another one.
    func nearestPoint(to point: PagePoint) -> PagePoint {
        sides.map { $0.nearestPoint(to: point) }.reduce(sides[0].start) {
            $1.distance(to: point) < $0.distance(to: point) ? $1 : $0
        }
    }

    /// Whether a round tool with this radius touches the line of the shape on its way from one point to another.
    public func isTouched(from start: PagePoint, to end: PagePoint, radius: Double) -> Bool {
        let tool = Segment(start: start, end: end)
        return sides.contains { $0.distance(to: tool) <= radius + halfWidth }
    }

    /// An open line contains nothing.
    public func contains(_ point: PagePoint) -> Bool {
        area?.contains(point) ?? false
    }

    /// Whether everything that is visible of a stroke is inside, with its whole width.
    public func contains(_ trace: StrokeTrace) -> Bool {
        !trace.lines.isEmpty && encloses(trace.lines)
    }

    public func contains(_ other: ItemTrace) -> Bool {
        encloses(other.sides.map { StrokeTrace.Line(start: $0.start, end: $0.end, radius: other.halfWidth) })
    }

    private func encloses(_ lines: [StrokeTrace.Line]) -> Bool {
        lines.allSatisfy { line in
            let margins = [(line.radius, 0), (-line.radius, 0), (0, line.radius), (0, -line.radius)]
            let areEndsInside = [line.start, line.end].allSatisfy { end in
                margins.allSatisfy { contains(end + PagePoint(x: $0.0, y: $0.1)) }
            }
            // A line can leave a concave shape and come back.
            return areEndsInside && !sides.contains { $0.crosses(Segment(start: line.start, end: line.end)) }
        }
    }

    /// A long side can be partly in a region.
    private static let partsPerSide = 16

    /// Whether more than half of the outline is in a region.
    public func isMostly(in region: Region) -> Bool {
        let (inside, total) = sides.reduce((0.0, 0.0)) { sum, side in
            let length = side.start.distance(to: side.end)
            let parts = (0..<Self.partsPerSide).count { part in
                let position = (Double(part) + 0.5) / Double(Self.partsPerSide)
                return region.contains(side.start + (side.end - side.start) * position)
            }
            return (sum.0 + length * Double(parts) / Double(Self.partsPerSide), sum.1 + length)
        }
        return inside > total / 2
    }
}

extension PathData {
    fileprivate var isClosed: Bool { elements.last == .close }

    /// The first part of the path as straight lines.
    var sides: [Segment] {
        let points = flattened[0]
        return zip(points, points.dropFirst() + (isClosed ? points.prefix(1) : [])).map(Segment.init)
    }
}

/// A place on the frame of a shape at which it can be made larger or smaller.
public struct ResizeHandle: Hashable, Sendable {
    /// From 0 to 1 relative to the frame. A handle in the middle of a side moves only that side.
    public let position: PagePoint

    public static let all = [0, 0.5, 1].flatMap { y in
        [0, 0.5, 1].map { ResizeHandle(position: PagePoint(x: $0, y: y)) }
    }.filter { $0.position != PagePoint(x: 0.5, y: 0.5) }

    public var isCorner: Bool { position.x != 0.5 && position.y != 0.5 }

    /// The place that stays where it is.
    public var opposite: ResizeHandle {
        ResizeHandle(position: PagePoint(x: 1 - position.x, y: 1 - position.y))
    }
}

extension PageShape {
    private static let smallestSide = 8.0

    /// The corners of the frame where they are on the page, clockwise.
    public var corners: [PagePoint] {
        frame.corners.map(turn.applied)
    }

    /// Where a handle is on the page.
    public func place(of handle: ResizeHandle) -> PagePoint {
        turn.applied(to: frame.point(at: handle.position))
    }

    /// Moves a handle to a point of the page. The other side stays where it is, also if the shape is turned.
    public func resized(moving handle: ResizeHandle, to point: PagePoint) -> PageShape {
        let back = PageTransform.turning(by: -rotation * .pi / 180, around: frame.center)
        let local = back.applied(to: point)
        let position = handle.position
        func length(_ old: Double, _ start: Double, _ position: Double, _ point: Double) -> Double {
            switch position {
            case 0: max(start + old - point, Self.smallestSide)
            case 1: max(point - start, Self.smallestSide)
            default: old
            }
        }
        let width = length(frame.width, frame.x, position.x, local.x)
        let height = length(frame.height, frame.y, position.y, local.y)
        let anchor = handle.opposite.position
        let fixed = turn.applied(to: frame.point(at: anchor))
        let new = PageRect(x: frame.x, y: frame.y, width: width, height: height)
        let turned = PageTransform.turning(by: rotation * .pi / 180, around: new.center).applied(
            to: new.point(at: anchor)
        )
        let distance = fixed - turned
        return resized(to: PageRect(x: new.x + distance.x, y: new.y + distance.y, width: width, height: height))
    }

    /// Larger or smaller in both directions, while the opposite of a handle stays where it is.
    public func scaled(by scale: Double, holding handle: ResizeHandle) -> PageShape {
        let scale = max(scale, Self.smallestSide / max(frame.width, frame.height, Self.smallestSide))
        let fixed = place(of: handle.opposite)
        let center = fixed + (frame.center - fixed) * scale
        let (width, height) = (frame.width * scale, frame.height * scale)
        return resized(
            to: PageRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        )
    }

    /// The corner that is nearest to a point. The pen holds it after a shape was drawn.
    public func nearestCorner(to point: PagePoint) -> ResizeHandle {
        let corners = ResizeHandle.all.filter(\.isCorner)
        return corners.dropFirst().reduce(corners[0]) { nearest, corner in
            place(of: corner).distance(to: point) < place(of: nearest).distance(to: point) ? corner : nearest
        }
    }
}
