public import NotebookFormat

/// The line a stroke has left on the page, with its width at each point. Used to find strokes under a tool.
public struct StrokeTrace: Sendable {
    private struct Piece {
        var segment: Segment
        /// Half the width of the mark.
        var radius: Double

        /// Corners of the boxes around both ends.
        var corners: [PagePoint] {
            let margin = PagePoint(x: radius, y: radius)
            return [segment.start - margin, segment.start + margin, segment.end - margin, segment.end + margin]
        }
    }

    private static let longestStep = 3.0
    private static let mostSteps = 16

    /// Without the parts that were erased.
    private let pieces: [Piece]
    /// The box around what is visible, or `nil` if nothing is.
    public let bounds: PageRect?

    public init(_ stroke: Stroke) {
        let mask = stroke.mask.map(Region.init)
        let scale = stroke.transform.largestScale
        let samples = Self.samples(along: stroke.points)
        let ends = samples.count > 1 ? Array(samples.dropFirst()) : samples
        pieces = zip(samples, ends).compactMap { start, end in
            let middle = (start.position + end.position) * 0.5
            guard mask?.contains(middle) ?? true else { return nil }
            let segment = Segment(
                start: stroke.transform.applied(to: start.position),
                end: stroke.transform.applied(to: end.position)
            )
            return Piece(segment: segment, radius: max(start.radius, end.radius) * scale)
        }
        bounds = PageRect(around: pieces.flatMap(\.corners))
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

// MARK: - The curve

extension StrokeTrace {
    struct Sample {
        var position: PagePoint
        var radius: Double
    }

    /// Points on the spline of section 6.2 of the specification, dense enough to follow its bends.
    static func samples(along points: [StrokePoint]) -> [Sample] {
        let controls = points.map {
            Sample(position: PagePoint(x: $0.x, y: $0.y), radius: max($0.width, $0.height) / 2)
        }
        guard controls.count > 1 else { return controls }
        var samples = [controls[0]]
        for index in 0..<(controls.count - 1) {
            let (from, to) = (controls[index], controls[index + 1])
            let before = index > 0 ? controls[index - 1] : to.mirrored(at: from)
            let after = index + 2 < controls.count ? controls[index + 2] : from.mirrored(at: to)
            let length = from.position.distance(to: to.position)
            let steps = min(max(Int((length / longestStep).rounded(.up)), 1), mostSteps)
            for step in 1...steps {
                samples.append(spline(before, from, to, after, at: Double(step) / Double(steps)))
            }
        }
        return samples
    }

    private static func spline(_ p0: Sample, _ p1: Sample, _ p2: Sample, _ p3: Sample, at t: Double) -> Sample {
        let weights = [
            (1 - t) * (1 - t) * (1 - t), 3 * t * t * t - 6 * t * t + 4, -3 * t * t * t + 3 * t * t + 3 * t + 1,
            t * t * t,
        ]
        var result = Sample(position: PagePoint(x: 0, y: 0), radius: 0)
        for (point, weight) in zip([p0, p1, p2, p3], weights) {
            result.position = result.position + point.position * (weight / 6)
            result.radius += point.radius * weight / 6
        }
        return result
    }
}

extension StrokeTrace.Sample {
    /// The phantom point beyond an end of the stroke. With it, the curve ends exactly at the last control point.
    fileprivate func mirrored(at end: Self) -> Self {
        Self(position: end.position * 2 - position, radius: max(2 * end.radius - radius, 0))
    }
}
