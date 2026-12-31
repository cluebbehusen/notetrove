public import NotebookFormat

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
