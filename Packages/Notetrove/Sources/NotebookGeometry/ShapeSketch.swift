import Foundation
public import NotebookFormat

/// What someone has drawn roughly and wants to be clean.
public enum ShapeSketch: Hashable, Sendable {
    case line(from: PagePoint, to: PagePoint)
    case arrow(from: PagePoint, to: PagePoint)
    /// The rotation is in degrees.
    case shape(PageShape.Kind, PageRect, rotation: Double)

    /// Smaller sketches are more likely letters.
    private static let smallestSize = 14.0

    /// Recognizes the shape of a stroke, or `nil` if it looks like none.
    public init?(_ stroke: [PagePoint]) {
        let points = stroke.withoutRepetitions
        guard let bounds = PageRect(around: points), max(bounds.width, bounds.height) >= Self.smallestSize else {
            return nil
        }
        if let line = Self.straightLine(points) ?? Self.arrow(points) {
            self = line
        } else if let loop = SketchLoop(points), let shape = loop.shape {
            self = shape
        } else {
            return nil
        }
    }
}

// MARK: - Lines

extension ShapeSketch {
    /// Shorter ones are more likely letters or dashes.
    private static let shortestLine = 30.0
    /// How far a straight line can bend, as a part of its length.
    private static let straightness = 0.08
    /// Lines that are nearly level or upright become exactly that. In radians.
    private static let levelAngle = 5.0 * .pi / 180

    private static func straightLine(_ points: [PagePoint]) -> ShapeSketch? {
        guard isStraight(points) else { return nil }
        let (start, end) = (points[0], points[points.count - 1])
        let length = start.distance(to: end)
        // A small hook appears when the pen is lifted. A line that turns back is something else.
        guard length >= shortestLine, points.pathLength < length * 1.2 else { return nil }
        return .line(from: start, to: end)
    }

    private static func isStraight(_ points: [PagePoint]) -> Bool {
        let (start, end) = (points[0], points[points.count - 1])
        let line = Segment(start: start, end: end)
        return points.allSatisfy { line.distance(to: $0) < start.distance(to: end) * straightness }
    }

    /// A shaft, and then a head that goes back on one or both sides.
    private static func arrow(_ points: [PagePoint]) -> ShapeSketch? {
        let start = points[0]
        let distances = points.map(start.distance)
        let length = distances.reduce(0, max)
        guard length >= shortestLine, let turn = turningPoint(distances, by: length * 0.05),
            distances[turn] > length * 0.7,
            isStraight(Array(points[...turn]))
        else { return nil }
        let direction = (points[turn] - start) * (1 / distances[turn])
        let head = Array(points[turn...])
        // The box around the head, along the shaft and across.
        let box = PageRect(
            around: PagePoint(x: distances[turn], y: 0),
            head.map { PagePoint(x: ($0 - start).dot(direction), y: ($0 - start).cross(direction)) }
        )
        guard box.width > length * 0.05, box.width < length * 0.6, box.height > length * 0.06,
            box.height < length * 0.9, head.pathLength < length * 2
        else { return nil }
        return .arrow(from: start, to: start + direction * (box.x + box.width))
    }

    /// Where the way leads back for the first time, by more than a small hook.
    private static func turningPoint(_ distances: [Double], by least: Double) -> Int? {
        var farthest = 0
        for (index, distance) in distances.enumerated() {
            if distance > distances[farthest] { farthest = index }
            if distance < distances[farthest] - least { return farthest }
        }
        return nil
    }

    /// The end of a line that is exactly level or upright if it nearly was.
    public static func leveled(_ end: PagePoint, from start: PagePoint) -> PagePoint {
        let (across, down) = (abs(end.x - start.x), abs(end.y - start.y))
        if down < across * tan(levelAngle) { return PagePoint(x: end.x, y: start.y) }
        if across < down * tan(levelAngle) { return PagePoint(x: start.x, y: end.y) }
        return end
    }
}

// MARK: - Closed shapes

/// A stroke that ends where it began.
///
/// It is compared in a square, so that a flat box and a tall one look the same.
struct SketchLoop {
    private static let count = 96
    /// The largest gap between both ends, as a part of the length of the stroke.
    private static let largestGap = 0.12
    /// In radians.
    private static let flatTurn = 38.0 * .pi / 180

    let bounds: PageRect
    /// Evenly spaced on the way around, from 0 to 1 in the bounds.
    let points: [PagePoint]

    init?(_ stroke: [PagePoint]) {
        guard let points = Self.closed(stroke), let bounds = PageRect(around: points),
            min(bounds.width, bounds.height) > max(bounds.width, bounds.height) * 0.08
        else { return nil }
        self.bounds = bounds
        let relative = points.map {
            PagePoint(x: ($0.x - bounds.x) / bounds.width, y: ($0.y - bounds.y) / bounds.height)
        }
        self.points = (relative + relative.prefix(1)).spaced(Self.count)
    }

    /// Leaves out the tails where the ends cross each other or pass by. `nil` if the ends are too far apart.
    private static func closed(_ stroke: [PagePoint]) -> [PagePoint]? {
        let length = stroke.pathLength
        let even = stroke.spaced(160)
        let tail = even.count / 6
        var best = (distance: Double.infinity, start: 0, end: even.count - 1)
        for start in 0..<tail {
            for end in (even.count - tail)..<even.count {
                // Without a small cost, the loop would lose a corner to save a tiny gap.
                let cost = Double(start + even.count - 1 - end) * length * 0.000_4
                let distance = even[start].distance(to: even[end]) + cost
                if distance < best.distance { best = (distance, start, end) }
            }
        }
        guard best.distance < length * largestGap else { return nil }
        return Array(even[best.start...best.end])
    }

    // MARK: What it is

    var shape: ShapeSketch? {
        let corners = corners
        if let ellipse = ellipse(besides: corners) { return ellipse }
        switch corners.count {
        case 3: return triangle(corners)
        case 4: return quadrilateral(corners)
        case 5...8: return polygon(corners)
        default: return nil
        }
    }

    /// Where the outline turns, simplified until only the important points are left.
    private var corners: [PagePoint] {
        let center = PagePoint(x: 0.5, y: 0.5)
        let first = points.farthest(center.distance)
        let turned = Array(points[first...] + points[..<first]) + [points[first]]
        var corners = Array(turned.simplified(tolerance: 0.09).dropLast())
        dropFlatCorners(of: &corners)
        // A rounded corner can become two points.
        var index = 0
        while corners.count > 3, index < corners.count {
            let next = (index + 1) % corners.count
            if corners[index].distance(to: corners[next]) < 0.2 {
                corners[index] = (corners[index] + corners[next]) * 0.5
                corners.remove(at: next)
                index = 0
            } else {
                index += 1
            }
        }
        return corners
    }

    /// A wobbly side isn't two sides.
    private func dropFlatCorners(of corners: inout [PagePoint]) {
        while corners.count > 3 {
            let turns = corners.indices.map { index in
                let before = corners[(index + corners.count - 1) % corners.count]
                let after = corners[(index + 1) % corners.count]
                let (arriving, leaving) = (corners[index] - before, after - corners[index])
                return abs(atan2(arriving.cross(leaving), arriving.dot(leaving)))
            }
            guard let flattest = turns.indices.min(by: { turns[$0] < turns[$1] }), turns[flattest] < Self.flatTurn
            else {
                return
            }
            corners.remove(at: flattest)
        }
    }

    /// How far the points are from an outline on average.
    private func error(to outline: [PagePoint]) -> Double {
        let sides = zip(outline, outline.dropFirst() + outline.prefix(1)).map(Segment.init)
        return points.reduce(0) { sum, point in
            sum + sides.map { $0.distance(to: point) }.reduce(.infinity, min)
        } / Double(points.count)
    }

    /// How far the points are from a circle on average.
    private var roundness: Double {
        let center = PagePoint(x: 0.5, y: 0.5)
        return points.reduce(0) { $0 + abs($1.distance(to: center) - 0.5) } / Double(points.count)
    }

    /// `nil` if the outline isn't round, or if straight sides between the corners fit it much better.
    private func ellipse(besides corners: [PagePoint]) -> ShapeSketch? {
        let level = (shape: ShapeSketch.shape(.ellipse, bounds.evened, rotation: 0), error: roundness)
        let best = level.error < 0.045 ? level : turnedEllipse
        guard let best else { return nil }
        // Boxes and diamonds that are drawn quickly have bent sides and are nearly round.
        let most = corners.count > 4 ? 0.045 : 0.03
        return best.error < most && error(to: corners) > best.error * 0.55 ? best.shape : nil
    }

    /// An oval that was drawn at an angle, and how far the points are from it.
    private var turnedEllipse: (shape: ShapeSketch, error: Double)? {
        let outline = points.map(bounds.point)
        let center = outline.reduce(PagePoint(x: 0, y: 0), +) * (1 / Double(outline.count))
        let (across, down, both) = outline.reduce((0.0, 0.0, 0.0)) { sum, point in
            let place = point - center
            return (sum.0 + place.x * place.x, sum.1 + place.y * place.y, sum.2 + place.x * place.y)
        }
        let angle = atan2(2 * both, across - down) / 2
        let turned = outline.map(PageTransform.turning(by: -angle, around: center).applied)
        let frame = PageRect(around: turned[0], turned)
        guard frame.width > frame.height * 1.12 else { return nil }
        let error =
            turned.reduce(0) { sum, point in
                let place = point - frame.center
                let distance = PagePoint(x: place.x / frame.width, y: place.y / frame.height)
                return sum + abs(distance.dot(distance).squareRoot() - 0.5)
            } / Double(turned.count)
        // The frame turns around its own center, which isn't exactly the one of the points.
        let middle = PageTransform.turning(by: angle, around: center).applied(to: frame.center)
        let place = PageRect(
            x: middle.x - frame.width / 2,
            y: middle.y - frame.height / 2,
            width: frame.width,
            height: frame.height
        )
        return (.shape(.ellipse, place, rotation: angle * 180 / .pi), error)
    }

    private func triangle(_ corners: [PagePoint]) -> ShapeSketch? {
        guard error(to: corners) < 0.06 else { return nil }
        let sorted = corners.sorted { $0.y < $1.y }
        let isUpright = (0.3...0.7).contains(sorted[0].x) && sorted[1].y > 0.8
        return .shape(isUpright ? .triangle : .polygon(corners), bounds, rotation: 0)
    }

    private func quadrilateral(_ corners: [PagePoint]) -> ShapeSketch? {
        let square = PageRect(x: 0, y: 0, width: 1, height: 1).corners
        let diamond = [
            PagePoint(x: 0.5, y: 0), PagePoint(x: 1, y: 0.5), PagePoint(x: 0.5, y: 1), PagePoint(x: 0, y: 0.5),
        ]
        /// The largest distance between a corner of the ideal shape and the nearest one that was drawn.
        func distance(to ideal: [PagePoint]) -> Double {
            ideal.map { goal in corners.map(goal.distance).reduce(.infinity, min) }.reduce(0, max)
        }
        let (toSquare, toDiamond) = (distance(to: square), distance(to: diamond))
        guard error(to: corners) < 0.06, min(toSquare, toDiamond) < 0.36 else { return nil }
        return toSquare < toDiamond
            ? .shape(.rectangle(radius: 0), bounds.evened, rotation: 0) : .shape(.diamond, bounds.evened, rotation: 0)
    }

    private func polygon(_ corners: [PagePoint]) -> ShapeSketch? {
        error(to: corners) < 0.03 ? .shape(.polygon(corners), bounds, rotation: 0) : nil
    }
}

extension PageRect {
    /// A square if it nearly is one.
    fileprivate var evened: PageRect {
        guard abs(width - height) < max(width, height) * 0.08 else { return self }
        let side = (width + height) / 2
        return PageRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }
}

// MARK: - Points of a stroke

extension [PagePoint] {
    fileprivate var withoutRepetitions: [PagePoint] {
        reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }

    fileprivate var pathLength: Double {
        zip(self, dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// The place of the point with the largest value.
    fileprivate func farthest(_ distance: (PagePoint) -> Double) -> Int {
        let distances = map(distance)
        return indices.reduce(0) { distances[$1] > distances[$0] ? $1 : $0 }
    }

    /// The same way with this many points in equal distances.
    fileprivate func spaced(_ count: Int) -> [PagePoint] {
        let step = pathLength / Double(count - 1)
        var result = [self[0]]
        var rest = step
        for (start, end) in zip(self, dropFirst()) {
            let length = start.distance(to: end)
            var position = 0.0
            while length - position >= rest, result.count < count {
                position += rest
                result.append(start + (end - start) * (position / length))
                rest = step
            }
            rest -= length - position
        }
        return result
    }

    /// Leaves out points that are closer than this to the line between their neighbors.
    fileprivate func simplified(tolerance: Double) -> [PagePoint] {
        let line = Segment(start: self[0], end: self[count - 1])
        let farthest = farthest(line.distance)
        guard line.distance(to: self[farthest]) > tolerance else { return [self[0], self[count - 1]] }
        return self[...farthest].map(\.self).simplified(tolerance: tolerance).dropLast()
            + self[farthest...].map(\.self).simplified(tolerance: tolerance)
    }
}
