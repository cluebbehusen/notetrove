public import NotebookFormat

extension PageConnector {
    /// The same connector with its line computed anew. An end that is attached to something else than one of these shapes
    /// stays where the line ended before.
    public func routed(among shapes: [ItemID: PageShape]) -> PageConnector {
        let old = path.points
        let start = RouteEnd(from, among: shapes, before: old[0])
        let end = RouteEnd(to, among: shapes, before: old[old.count - 1])
        var new = self
        new.path =
            switch route {
            case .straight: .polygon([start.point] + bends + [end.point], isClosed: false)
            case .curve: .curve(from: start, through: bends, to: end)
            case .orthogonal: .polygon(rightAngles(from: start, to: end), isClosed: false)
            }
        return new.placingLabel(as: self)
    }

    private func rightAngles(from start: RouteEnd, to end: RouteEnd) -> [PagePoint] {
        let stops = [start] + bends.map { RouteEnd(point: $0) } + [end]
        let boxes = [start.box, end.box].compactMap(\.self)
        let way = zip(stops, stops.dropFirst()).flatMap { RightAngles.way(from: $0, to: $1, around: boxes) }
        return way.withoutStops
    }
}

/// Where a line begins or ends.
struct RouteEnd {
    let point: PagePoint
    /// Away from the shape that it is attached to.
    var direction: PagePoint?
    /// Around that shape.
    var box: PageRect?

    init(point: PagePoint) {
        self.point = point
    }

    fileprivate init(_ end: PageConnector.End, among shapes: [ItemID: PageShape], before: PagePoint) {
        switch end {
        case .free(let point): self.point = point
        case .attached(let item, let position):
            let shape = shapes[item]
            let attachment = shape?.attachment(at: position)
            point = attachment?.point ?? before
            direction = attachment?.direction
            box = shape?.bounds
        }
    }
}

extension PathData {
    /// Leaves both ends in their direction, and is smooth where it passes through the points between.
    fileprivate static func curve(from start: RouteEnd, through bends: [PagePoint], to end: RouteEnd) -> PathData {
        let points = [start.point] + bends + [end.point]
        let pulls = points.indices.map { index -> PagePoint in
            let (before, after) = (points[max(index - 1, 0)], points[min(index + 1, points.count - 1)])
            let isEnd = index == 0 || index == points.count - 1
            let direction = index == 0 ? start.direction : end.direction.map { $0 * -1 }
            guard isEnd, let direction else { return (after - before) * (isEnd ? 1.0 / 3 : 1.0 / 6) }
            return direction * (before.distance(to: after) * 0.4)
        }
        return PathData(
            [.move(points[0])]
                + points.indices.dropFirst().map { index in
                    .cubic(points[index - 1] + pulls[index - 1], points[index] - pulls[index], points[index])
                }
        )
    }
}

extension [PagePoint] {
    /// Only the points at which the direction changes.
    fileprivate var withoutStops: [PagePoint] {
        let points = reduce(into: [PagePoint]()) { if $0.last != $1 { $0.append($1) } }
        let turns = points.indices.dropFirst().dropLast().filter { index in
            let (arriving, leaving) = (points[index] - points[index - 1], points[index + 1] - points[index])
            return abs(arriving.cross(leaving)) > 0.000_000_1 || arriving.dot(leaving) < 0
        }
        return [self[0]] + turns.map { points[$0] } + [self[count - 1]]
    }
}
