/// The box around the control points of a stroke and their width. A mask is ignored.
///
/// In units of 1/2000 point the edges are integers unless the stroke has a transform. All implementations of the format
/// therefore agree on strokes that are exactly 6 points apart.
struct StrokeBounds {
    private static let unitsPerPoint = 2000.0
    private static let gap = 6 * unitsPerPoint

    private var left: Double
    private var top: Double
    private var right: Double
    private var bottom: Double

    /// `nil` if the stroke is damaged.
    init?(_ stroke: JSONObject) {
        guard let x = StrokeChannel.x.steps(of: stroke), let y = StrokeChannel.y.steps(of: stroke),
            let width = StrokeChannel.width.steps(of: stroke), let height = StrokeChannel.height.steps(of: stroke)
        else { return nil }
        let half = (width + height).reduce(-.max, max)
        left = Double(20 * x.reduce(.max, min) - half)
        top = Double(20 * y.reduce(.max, min) - half)
        right = Double(20 * x.reduce(-.max, max) + half)
        bottom = Double(20 * y.reduce(-.max, max) + half)
        if let transform = stroke["transform"] {
            guard let elements = transform.elements, elements.count == 6 else { return nil }
            let numbers = elements.compactMap(\.number)
            guard numbers.count == 6 else { return nil }
            apply(numbers)
        }
    }

    /// Whether the two are at least 6 points apart, horizontally or vertically.
    func isApart(from other: StrokeBounds) -> Bool {
        right + Self.gap <= other.left || other.right + Self.gap <= left || bottom + Self.gap <= other.top
            || other.bottom + Self.gap <= top
    }

    private mutating func apply(_ m: [Double]) {
        let corners = [(left, top), (left, bottom), (right, top), (right, bottom)]
        let x = corners.map { m[0] * $0 + m[2] * $1 + m[4] * Self.unitsPerPoint }.sorted()
        let y = corners.map { m[1] * $0 + m[3] * $1 + m[5] * Self.unitsPerPoint }.sorted()
        (left, right) = (x[0], x[3])
        (top, bottom) = (y[0], y[3])
    }
}
