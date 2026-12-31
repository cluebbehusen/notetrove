public import NotebookFormat

/// A place on the outline of a shape at which a connector ends.
public struct AttachmentPoint: Hashable, Sendable {
    /// From 0 to 1 relative to the frame.
    public let position: PagePoint
    /// Where that is on the page.
    public let point: PagePoint
    /// Away from the shape, with a length of 1. Always level or upright on the page.
    let direction: PagePoint
    /// How far the outline was from the pen, `nil` if the line ends far inside.
    public var distance: Double?
}

extension PageShape {
    /// How near the middle of a side a connector has to end to be attached there, as a part of the shorter side.
    private static let pull = 0.3

    /// Where a line that comes from `other` and ends at `point` attaches. `nil` if it ends too far away.
    ///
    /// Near the outline it is the middle of a side or the nearest point. Further inside, it is the middle of the side that
    /// the line comes from. A line that is completely inside has nothing to do with the shape.
    public func attachment(near point: PagePoint, from other: PagePoint, reach: Double) -> AttachmentPoint? {
        let trace = ItemTrace(self)
        let nearest = outline.map(turn.applied).sides.nearestPoint(to: point)
        let distance = nearest.distance(to: point)
        guard distance <= reach else {
            return trace.contains(point) && !trace.contains(other) ? middles.nearest(to: other) : nil
        }
        let middle = middles.nearest(to: point)
        let pull = max(min(frame.width, frame.height) * Self.pull, reach)
        // An open line has no sides, so the middle could be beside it.
        let isMiddle = outline.elements.last == .close && middle.point.distance(to: point) <= pull
        var attachment = isMiddle ? middle : attachment(at: position(of: nearest))
        attachment.distance = distance
        return attachment
    }

    public func attachment(at position: PagePoint) -> AttachmentPoint {
        let sides = [
            (position.y, PagePoint(x: 0, y: -1)), (1 - position.x, PagePoint(x: 1, y: 0)),
            (1 - position.y, PagePoint(x: 0, y: 1)), (position.x, PagePoint(x: -1, y: 0)),
        ]
        let side = sides.dropFirst().reduce(sides[0]) { $1.0 < $0.0 ? $1 : $0 }.1
        let turned = turn.applied(to: side) - turn.applied(to: PagePoint(x: 0, y: 0))
        let isLevel = abs(turned.x) > abs(turned.y)
        return AttachmentPoint(
            position: position,
            point: turn.applied(to: frame.point(at: position)),
            direction: PagePoint(x: isLevel ? turned.x.sign.value : 0, y: isLevel ? 0 : turned.y.sign.value)
        )
    }

    /// The places above, right of, below, and left of the center.
    private var middles: [AttachmentPoint] {
        let sides = outline.sides
        let center = frame.center
        let reach = PagePoint(x: frame.width, y: frame.height)
        let ways = [(0.0, -1.0), (1, 0), (0, 1), (-1, 0)]
        return ways.map { x, y in
            let ray = Segment(start: center, end: center + PagePoint(x: x * reach.x, y: y * reach.y))
            let crossings = sides.compactMap(ray.crossing)
            // The outline of a polygon doesn't have to go around the center.
            let usual = PagePoint(x: center.x + x * reach.x / 2, y: center.y + y * reach.y / 2)
            let farthest = crossings.reduce(into: (distance: 0.0, point: usual)) { farthest, point in
                let distance = point.distance(to: center)
                if distance > farthest.distance { farthest = (distance, point) }
            }
            return attachment(at: relative(farthest.point))
        }
    }

    private func position(of point: PagePoint) -> PagePoint {
        relative(PageTransform.turning(by: -rotation * .pi / 180, around: frame.center).applied(to: point))
    }

    /// From 0 to 1 in the frame. A frame without a width has only a middle.
    private func relative(_ point: PagePoint) -> PagePoint {
        func part(_ value: Double, _ start: Double, _ length: Double) -> Double {
            length > 0 ? min(max((value - start) / length, 0), 1) : 0.5
        }
        return PagePoint(x: part(point.x, frame.x, frame.width), y: part(point.y, frame.y, frame.height))
    }
}

extension FloatingPointSign {
    fileprivate var value: Double { self == .minus ? -1 : 1 }
}

extension [AttachmentPoint] {
    fileprivate func nearest(to point: PagePoint) -> AttachmentPoint {
        dropFirst().reduce(self[0]) { $1.point.distance(to: point) < $0.point.distance(to: point) ? $1 : $0 }
    }
}

extension [Segment] {
    fileprivate func nearestPoint(to point: PagePoint) -> PagePoint {
        map { $0.nearestPoint(to: point) }.reduce(self[0].start) {
            $1.distance(to: point) < $0.distance(to: point) ? $1 : $0
        }
    }
}
