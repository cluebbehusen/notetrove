import NotebookFormat

/// Finds a way with right angles between two points: a short one with few turns, around the shapes at both ends.
///
/// Only lines that matter are tried: those of the ends, along the boxes, and halfway between.
struct RightAngles {
    /// A place in the grid, and the direction in which the way arrives there.
    private struct Step: Hashable {
        var column: Int
        var row: Int
        var direction: Int
    }

    /// Between a shape and a line that goes around it. The smaller ones are for shapes that are close together.
    private static let margins = [16.0, 8, 4, 2, 1, 0.4]
    /// In points of length. A detour of this length is better than another turn.
    private static let turnCost = 60.0
    private static let ways = [
        PagePoint(x: 0, y: -1), PagePoint(x: 1, y: 0), PagePoint(x: 0, y: 1), PagePoint(x: -1, y: 0),
    ]

    private let columns: [Double]
    private let rows: [Double]
    private let middle: PagePoint
    private let boxes: [PageRect]

    static func way(from start: RouteEnd, to end: RouteEnd, around boxes: [PageRect]) -> [PagePoint] {
        for margin in margins {
            let wide = boxes.map { $0.widened(by: margin) }
            if let way = way(from: start, to: end, avoiding: wide, margin: margin) { return way }
        }
        // The shapes overlap. The line has to cross them then.
        let (first, last) = (start.exit(margin: margins[0]), end.exit(margin: margins[0]))
        return [start.point, first, PagePoint(x: last.x, y: first.y), last, end.point]
    }

    private static func way(
        from start: RouteEnd,
        to end: RouteEnd,
        avoiding boxes: [PageRect],
        margin: Double
    ) -> [PagePoint]? {
        let (first, last) = (start.exit(margin: margin), end.exit(margin: margin))
        let grid = RightAngles(from: first, to: last, around: boxes)
        return grid.way(from: first, start.direction, to: last, end.direction).map { [start.point] + $0 + [end.point] }
    }

    private init(from start: PagePoint, to end: PagePoint, around boxes: [PageRect]) {
        self.boxes = boxes
        var (left, right) = (min(start.x, end.x), max(start.x, end.x))
        var (top, bottom) = (min(start.y, end.y), max(start.y, end.y))
        middle = PagePoint(x: (left + right) / 2, y: (top + bottom) / 2)
        for box in boxes {
            (left, right) = (min(left, box.x), max(right, box.x + box.width))
            (top, bottom) = (min(top, box.y), max(bottom, box.y + box.height))
        }
        columns = Set([start.x, end.x, middle.x, left, right] + boxes.flatMap { [$0.x, $0.x + $0.width] }).sorted()
        rows = Set([start.y, end.y, middle.y, top, bottom] + boxes.flatMap { [$0.y, $0.y + $0.height] }).sorted()
    }

    private func point(_ step: Step) -> PagePoint {
        PagePoint(x: columns[step.column], y: rows[step.row])
    }

    /// The cheapest way first, until the end is reached.
    private func way(
        from start: PagePoint,
        _ leaving: PagePoint?,
        to end: PagePoint,
        _ arriving: PagePoint?
    ) -> [PagePoint]? {
        var costs: [Step: Double] = [:]
        var before: [Step: Step] = [:]
        // In a fixed order, so that equally good ways don't change places from one time to the next.
        var open: [(step: Step, cost: Double)] = []
        for (index, way) in Self.ways.enumerated() where leaving == nil || leaving == way {
            let step = Step(column: columns.place(of: start.x), row: rows.place(of: start.y), direction: index)
            costs[step] = 0
            open.append((step, 0))
        }
        while let index = open.indices.min(by: { open[$0].cost < open[$1].cost }) {
            let (step, cost) = open.remove(at: index)
            if point(step) == end, arriving == nil || Self.ways[step.direction] == arriving.map({ $0 * -1 }) {
                return Array(sequence(first: step) { before[$0] }).reversed().map(point)
            }
            for (next, price) in neighbors(of: step) where costs[next].map({ cost + price < $0 }) ?? true {
                costs[next] = cost + price
                before[next] = step
                open.append((next, cost + price))
            }
        }
        return nil
    }

    /// Turning on the spot, or going on to the next line of the grid.
    private func neighbors(of step: Step) -> [(Step, Double)] {
        let here = point(step)
        let isMiddle = here.x == middle.x || here.y == middle.y
        let turns = [1, 3].map { turn in
            (
                Step(column: step.column, row: step.row, direction: (step.direction + turn) % 4),
                Self.turnCost - (isMiddle ? 1 : 0)
            )
        }
        let way = Self.ways[step.direction]
        let next = Step(column: step.column + Int(way.x), row: step.row + Int(way.y), direction: step.direction)
        guard columns.indices.contains(next.column), rows.indices.contains(next.row) else { return turns }
        let there = point(next)
        let center = (here + there) * 0.5
        return boxes.contains { $0.encloses(center) } ? turns : turns + [(next, here.distance(to: there))]
    }
}

extension RouteEnd {
    /// Straight out of the shape, as far as other lines stay away from it.
    fileprivate func exit(margin: Double) -> PagePoint {
        guard let direction, let box = box?.widened(by: margin) else { return point }
        let edge = box.center + PagePoint(x: direction.x * box.width / 2, y: direction.y * box.height / 2)
        return direction.x == 0 ? PagePoint(x: point.x, y: edge.y) : PagePoint(x: edge.x, y: point.y)
    }
}

extension PageRect {
    fileprivate func widened(by margin: Double) -> PageRect {
        PageRect(x: x - margin, y: y - margin, width: width + 2 * margin, height: height + 2 * margin)
    }

    /// Not on the edge, where lines may go.
    fileprivate func encloses(_ point: PagePoint) -> Bool {
        let tolerance = 0.001
        return point.x > x + tolerance && point.x < x + width - tolerance && point.y > y + tolerance
            && point.y < y + height - tolerance
    }
}

extension [Double] {
    /// Of the nearest value.
    fileprivate func place(of value: Double) -> Int {
        indices.reduce(0) { abs(self[$1] - value) < abs(self[$0] - value) ? $1 : $0 }
    }
}
