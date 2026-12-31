import Foundation
public import NotebookFormat

extension PagePoint {
    public static func + (left: PagePoint, right: PagePoint) -> PagePoint {
        PagePoint(x: left.x + right.x, y: left.y + right.y)
    }

    public static func - (left: PagePoint, right: PagePoint) -> PagePoint {
        PagePoint(x: left.x - right.x, y: left.y - right.y)
    }

    static func * (point: PagePoint, factor: Double) -> PagePoint {
        PagePoint(x: point.x * factor, y: point.y * factor)
    }

    func dot(_ other: PagePoint) -> Double {
        x * other.x + y * other.y
    }

    func cross(_ other: PagePoint) -> Double {
        x * other.y - y * other.x
    }

    public func distance(to other: PagePoint) -> Double {
        (self - other).dot(self - other).squareRoot()
    }
}

/// A straight line between two points.
struct Segment {
    var start: PagePoint
    var end: PagePoint

    func distance(to point: PagePoint) -> Double {
        nearestPoint(to: point).distance(to: point)
    }

    func distance(to other: Segment) -> Double {
        if crosses(other) { return 0 }
        return min(
            distance(to: other.start),
            distance(to: other.end),
            other.distance(to: start),
            other.distance(to: end)
        )
    }

    /// The point nearest to another one.
    func nearestPoint(to point: PagePoint) -> PagePoint {
        let direction = end - start
        let length = direction.dot(direction)
        let position = length > 0 ? min(max((point - start).dot(direction) / length, 0), 1) : 0
        return start + direction * position
    }

    /// Where both meet, `nil` if they don't.
    func crossing(_ other: Segment) -> PagePoint? {
        let (own, others) = (end - start, other.end - other.start)
        let across = own.cross(others)
        guard across != 0 else { return nil }
        let position = (other.start - start).cross(others) / across
        let otherPosition = (other.start - start).cross(own) / across
        return (0...1).contains(position) && (0...1).contains(otherPosition) ? start + own * position : nil
    }

    /// Touching isn't crossing.
    func crosses(_ other: Segment) -> Bool {
        let (own, others) = (end - start, other.end - other.start)
        let sides = own.cross(other.start - start) * own.cross(other.end - start)
        let otherSides = others.cross(start - other.start) * others.cross(end - other.start)
        return sides < 0 && otherSides < 0
    }
}

extension PageRect {
    /// The smallest rectangle around some points, or `nil` if there are none.
    init?(around points: some Collection<PagePoint>, margin: Double = 0) {
        guard let first = points.first else { return nil }
        self.init(around: first, points, margin: margin)
    }

    /// The smallest rectangle around a point and some others.
    init(around first: PagePoint, _ points: some Collection<PagePoint>, margin: Double = 0) {
        var (left, top, right, bottom) = (first.x, first.y, first.x, first.y)
        for point in points {
            left = min(left, point.x)
            top = min(top, point.y)
            right = max(right, point.x)
            bottom = max(bottom, point.y)
        }
        self.init(
            x: left - margin,
            y: top - margin,
            width: right - left + 2 * margin,
            height: bottom - top + 2 * margin
        )
    }

    public func contains(_ point: PagePoint) -> Bool {
        x <= point.x && point.x <= x + width && y <= point.y && point.y <= y + height
    }

    public func intersects(_ other: PageRect) -> Bool {
        x <= other.x + other.width && other.x <= x + width && y <= other.y + other.height && other.y <= y + height
    }

    /// `nil` if they have nothing in common.
    public func intersection(_ other: PageRect) -> PageRect? {
        let (left, top) = (max(x, other.x), max(y, other.y))
        let right = min(x + width, other.x + other.width)
        let bottom = min(y + height, other.y + other.height)
        guard left <= right, top <= bottom else { return nil }
        return PageRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public func union(_ other: PageRect) -> PageRect {
        let (left, top) = (min(x, other.x), min(y, other.y))
        let right = max(x + width, other.x + other.width)
        let bottom = max(y + height, other.y + other.height)
        return PageRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public var center: PagePoint {
        PagePoint(x: x + width / 2, y: y + height / 2)
    }
}

extension PageTransform {
    public static func translation(x: Double, y: Double) -> PageTransform {
        PageTransform(a: 1, b: 0, c: 0, d: 1, e: x, f: y)
    }

    /// Scales, and turns clockwise by an angle in radians, around a point that stays where it is.
    public static func turning(by angle: Double, scaledBy scale: Double = 1, around center: PagePoint) -> PageTransform
    {
        let (cosine, sine) = (cos(angle) * scale, sin(angle) * scale)
        let turned = PageTransform(a: cosine, b: sine, c: -sine, d: cosine, e: 0, f: 0)
        let moved = turned.applied(to: center)
        return turned.followed(by: .translation(x: center.x - moved.x, y: center.y - moved.y))
    }

    /// Applies this transform first, and then the other.
    public func followed(by next: PageTransform) -> PageTransform {
        PageTransform(
            a: next.a * a + next.c * b,
            b: next.b * a + next.d * b,
            c: next.a * c + next.c * d,
            d: next.b * c + next.d * d,
            e: next.a * e + next.c * f + next.e,
            f: next.b * e + next.d * f + next.f
        )
    }

    /// By how much lengths grow at most.
    var largestScale: Double {
        let (sum, difference) = (a * a + b * b + c * c + d * d, a * d - b * c)
        return ((sum + max(sum * sum - 4 * difference * difference, 0).squareRoot()) / 2).squareRoot()
    }
}
