public import NotebookFormat

/// Finds places at which a box lines up with others, or has the same distance from them as they have from each other.
public struct Guides: Sendable {
    public struct Line: Hashable, Sendable {
        public let start: PagePoint
        public let end: PagePoint
    }

    public struct Snap: Hashable, Sendable {
        /// How far the box has to move.
        public var distance = PagePoint(x: 0, y: 0)
        /// Shown between the boxes that line up, and never across one.
        public var lines: [Line] = []

        public init() {}
    }

    private let across: Row
    private let down: Row

    public init(_ boxes: [PageRect]) {
        across = Row(boxes)
        down = Row(boxes.map(\.mirrored))
    }

    /// The nearest place in every direction, if it is within `reach`.
    public func snap(_ box: PageRect, reach: Double, along axes: [ShapeAxis] = ShapeAxis.allCases) -> Snap {
        var snap = Snap()
        for axis in axes {
            let own = axis == .horizontal ? box : box.mirrored
            let row = axis == .horizontal ? across : down
            guard let distance = row.distance(for: own, reach: reach) else { continue }
            if axis == .horizontal { snap.distance.x = distance } else { snap.distance.y = distance }
        }
        // The lines depend on where the box is in both directions.
        let place = PageRect(
            x: box.x + snap.distance.x,
            y: box.y + snap.distance.y,
            width: box.width,
            height: box.height
        )
        for axis in axes {
            snap.lines +=
                axis == .horizontal
                ? across.lines(for: place)
                : down.lines(for: place.mirrored).map { Line(start: $0.start.mirrored, end: $0.end.mirrored) }
        }
        return snap
    }
}

/// Boxes from left to right. It looks for places in this direction only.
private struct Row {
    private static let tolerance = 0.01

    private let boxes: [PageRect]

    init(_ boxes: [PageRect]) {
        self.boxes = boxes.sorted { $0.x < $1.x }
    }

    func distance(for box: PageRect, reach: Double) -> Double? {
        let aligned = boxes.flatMap { other in
            pairs(box, other).map { $0.other - $0.own }
        }
        // Lining up with something is easier to see than an equal gap.
        return [aligned, gaps(near: box).map { $0.place - box.x }].lazy
            .compactMap { $0.filter { abs($0) <= reach }.min { abs($0) < abs($1) } }
            .first
    }

    func lines(for box: PageRect) -> [Guides.Line] {
        var lines: [Guides.Line] = []
        for place in [box.x, box.center.x, box.x + box.width] {
            let others = boxes.filter { other in
                pairs(box, other).contains {
                    abs($0.own - place) < Self.tolerance && abs($0.other - place) < Self.tolerance
                }
            }
            // Only the next box in each direction, because the line would cross it on the way to others.
            let above = others.filter { $0.y + $0.height <= box.y }.max { $0.y + $0.height < $1.y + $1.height }
            let below = others.filter { $0.y >= box.y + box.height }.min { $0.y < $1.y }
            if let above { lines.append(line(at: place, from: above.y + above.height, to: box.y)) }
            if let below { lines.append(line(at: place, from: box.y + box.height, to: below.y)) }
        }
        guard lines.isEmpty, let gap = gaps(near: box).first(where: { abs($0.place - box.x) < Self.tolerance }) else {
            return lines
        }
        return gap.lines
    }

    private func line(at x: Double, from top: Double, to bottom: Double) -> Guides.Line {
        Guides.Line(start: PagePoint(x: x, y: top), end: PagePoint(x: x, y: bottom))
    }

    /// An edge lines up with an edge, and a middle with a middle.
    private func pairs(_ own: PageRect, _ other: PageRect) -> [(own: Double, other: Double)] {
        let edges = [own.x, own.x + own.width].flatMap { edge in
            [(edge, other.x), (edge, other.x + other.width)]
        }
        return edges + [(own.center.x, other.center.x)]
    }

    /// Where a box would have to begin for equal gaps, and the lines in these gaps.
    private func gaps(near box: PageRect) -> [(place: Double, lines: [Guides.Line])] {
        let neighbors = boxes.filter { $0.y < box.y + box.height && $0.y + $0.height > box.y }
        let y = box.center.y
        func line(_ start: Double, _ end: Double) -> Guides.Line {
            Guides.Line(start: PagePoint(x: start, y: y), end: PagePoint(x: end, y: y))
        }
        guard var last = neighbors.first else { return [] }
        var pairs: [(PageRect, PageRect)] = []
        for box in neighbors.dropFirst() {
            pairs.append((last, box))
            // A wide box can reach farther to the right than those that begin after it.
            if box.x + box.width > last.x + last.width { last = box }
        }
        /// Something else can be in the gap or in the place already.
        func isFree(_ start: Double, _ end: Double) -> Bool {
            !neighbors.contains { $0.x < end && $0.x + $0.width > start }
        }
        return pairs.flatMap { left, right -> [(Double, [Guides.Line])] in
            let (start, end) = (left.x + left.width, right.x)
            let gap = end - start
            guard gap > 0 else { return [] }
            let after = right.x + right.width
            let half = (gap - box.width) / 2
            var places: [(Double, [Guides.Line])] = []
            if isFree(after, after + gap + box.width) {
                places.append((after + gap, [line(start, end), line(after, after + gap)]))
            }
            if isFree(left.x - gap - box.width, left.x) {
                places.append((left.x - gap - box.width, [line(left.x - gap, left.x), line(start, end)]))
            }
            if half > 0 {
                places.append((start + half, [line(start, start + half), line(end - half, end)]))
            }
            return places
        }
    }
}
