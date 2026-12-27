import Foundation
public import NotebookFormat

/// The visible mark of a stroke, as a bundle of thin round lines. Used to find strokes under a tool, and to mark them.
///
/// A round pen needs one line. A flat nib needs several next to each other, or the eraser would remove a marker stroke
/// from far above it. A stroke that was partly erased is divided into finer lines, because what is left can lie beside
/// its center.
public struct StrokeTrace: Sendable {
    private struct Piece {
        var segment: Segment
        /// Half the width of the line.
        var radius: Double

        /// Corners of the boxes around both ends.
        var corners: [PagePoint] {
            let margin = PagePoint(x: radius, y: radius)
            return [segment.start - margin, segment.start + margin, segment.end - margin, segment.end + margin]
        }
    }

    private let pieces: [Piece]
    /// The box around what is visible, or `nil` if nothing is.
    public let bounds: PageRect?

    public init(_ stroke: Stroke) {
        let mask = stroke.mask.map(Region.init)
        let samples = Self.samples(along: stroke.points)
        let lines = NibLines(samples, areFine: mask != nil)
        let dots = samples.map(lines.dots)
        let scale = stroke.transform.largestScale
        pieces = zip(dots, dots.count > 1 ? Array(dots.dropFirst()) : dots).flatMap { starts, ends in
            zip(starts, ends).compactMap { start, end in
                guard mask?.contains((start.position + end.position) * 0.5) ?? true else { return nil }
                let segment = Segment(
                    start: stroke.transform.applied(to: start.position),
                    end: stroke.transform.applied(to: end.position)
                )
                return Piece(segment: segment, radius: max(start.radius, end.radius) * scale)
            }
        }
        bounds = PageRect(around: pieces.flatMap(\.corners))
    }

    /// A line with round ends that covers a part of the mark.
    public struct Line: Hashable, Sendable {
        public let start: PagePoint
        public let end: PagePoint
        /// Half its width.
        public let radius: Double
    }

    public var lines: [Line] {
        pieces.map { Line(start: $0.segment.start, end: $0.segment.end, radius: $0.radius) }
    }

    /// Whether a round tool with this radius touches the stroke on its way from one point to another.
    public func isTouched(from start: PagePoint, to end: PagePoint, radius: Double) -> Bool {
        guard let bounds, let path = PageRect(around: [start, end], margin: radius), bounds.intersects(path) else {
            return false
        }
        let tool = Segment(start: start, end: end)
        return pieces.contains { $0.segment.distance(to: tool) <= $0.radius + radius }
    }

    /// Whether more than half of the visible stroke is in a region.
    public func isMostly(in region: Region) -> Bool {
        guard let bounds, let area = region.bounds, bounds.intersects(area) else { return false }
        var (inside, total) = (0.0, 0.0)
        for piece in pieces {
            // A dot has no length and still has to count.
            let length = max(piece.segment.start.distance(to: piece.segment.end), 0.001)
            total += length
            if region.contains((piece.segment.start + piece.segment.end) * 0.5) {
                inside += length
            }
        }
        return inside > total / 2
    }
}

// MARK: - The nib

/// Divides the nib of a stroke into round dots that together cover it.
private struct NibLines {
    struct Dot {
        var position: PagePoint
        var radius: Double
    }

    private static let mostLines = 9.0
    /// The center and six dots around it cover a circle well enough.
    private static let rosette =
        [PagePoint(x: 0, y: 0)]
        + (0..<6).map { index in
            PagePoint(x: cos(Double(index) * .pi / 3), y: sin(Double(index) * .pi / 3)) * 0.6
        }
    private static let rosetteRadius = 0.45

    private let count: Int
    private let areFine: Bool

    init(_ samples: [StrokeTrace.Sample], areFine: Bool) {
        let flatness = samples.reduce(1) { max($0, $1.length / max($1.thickness, 0.01)) }
        count = Int(min(flatness.rounded(.up), Self.mostLines))
        self.areFine = areFine
    }

    func dots(for sample: StrokeTrace.Sample) -> [Dot] {
        let radius = sample.thickness / 2
        let reach = PagePoint(x: cos(sample.angle), y: sin(sample.angle)) * ((sample.length - sample.thickness) / 2)
        let centers = (0..<count).map { index in
            let position = count > 1 ? 2 * Double(index) / Double(count - 1) - 1 : 0
            return sample.position + reach * position
        }
        guard areFine else { return centers.map { Dot(position: $0, radius: radius) } }
        return centers.flatMap { center in
            Self.rosette.map { Dot(position: center + $0 * radius, radius: radius * Self.rosetteRadius) }
        }
    }
}

// MARK: - The curve

extension StrokeTrace {
    struct Sample {
        var position: PagePoint
        /// The size of the nib along its long axis, and across.
        var length: Double
        var thickness: Double
        var angle: Double
    }

    private static let longestStep = 3.0
    private static let mostSteps = 64

    /// Points on the spline of section 6.2 of the specification, dense enough to follow its bends.
    static func samples(along points: [StrokePoint]) -> [Sample] {
        let controls = points.map(Sample.init)
        guard controls.count > 1 else { return controls }
        var samples = [controls[0]]
        for index in 0..<(controls.count - 1) {
            let (from, to) = (controls[index], controls[index + 1])
            let before = index > 0 ? controls[index - 1] : to.mirrored(at: from)
            let after = index + 2 < controls.count ? controls[index + 2] : from.mirrored(at: to)
            let part = [before, from, to, after]
            // Two points can be in the same place while the curve between them still bends.
            let distance = zip(part, part.dropFirst()).reduce(0) { max($0, $1.0.position.distance(to: $1.1.position)) }
            let steps = min(max(Int((distance / longestStep).rounded(.up)), 1), mostSteps)
            samples += (1...steps).map { spline(part, at: Double($0) / Double(steps)) }
        }
        return samples
    }

    private static func spline(_ controls: [Sample], at t: Double) -> Sample {
        let weights = [
            (1 - t) * (1 - t) * (1 - t), 3 * t * t * t - 6 * t * t + 4, -3 * t * t * t + 3 * t * t + 3 * t + 1,
            t * t * t,
        ]
        func mean(_ value: (Sample) -> Double) -> Double {
            zip(controls, weights).reduce(0) { $0 + value($1.0) * $1.1 } / 6
        }
        return Sample(
            position: PagePoint(x: mean(\.position.x), y: mean(\.position.y)),
            length: max(mean(\.length), 0),
            thickness: max(mean(\.thickness), 0),
            angle: mean(\.angle)
        )
    }
}

extension StrokeTrace.Sample {
    fileprivate init(_ point: StrokePoint) {
        let isLengthwise = point.width >= point.height
        self.init(
            position: PagePoint(x: point.x, y: point.y),
            length: max(point.width, point.height),
            thickness: min(point.width, point.height),
            angle: isLengthwise ? point.angle : point.angle + .pi / 2
        )
    }

    /// The phantom point beyond an end of the stroke. With it, the curve ends exactly at the last control point.
    fileprivate func mirrored(at end: Self) -> Self {
        Self(
            position: end.position * 2 - position,
            length: 2 * end.length - length,
            thickness: 2 * end.thickness - thickness,
            angle: 2 * end.angle - angle
        )
    }
}
