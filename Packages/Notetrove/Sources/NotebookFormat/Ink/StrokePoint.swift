/// A control point of a stroke. The curve passes near the points, as described in section 6.2 of the specification.
public struct StrokePoint: Hashable, Sendable {
    /// Upright, in radians and as precise as in a file.
    public static let upright = 1.571

    public var x: Double
    public var y: Double
    /// The full visible width of the mark along the nib's long axis, in points.
    public var width: Double
    /// The full visible width across the long axis.
    public var height: Double
    /// The direction of the nib's long axis, in radians clockwise from the x axis.
    public var angle: Double
    /// Seconds since the stroke began.
    public var time: Double
    /// Pressure, where 1 is average. It is already part of the width.
    public var force: Double
    public var altitude: Double
    public var opacity: Double
    public var spread: Double
    public var threshold: Double
    public var jitter: Double

    public init(
        x: Double,
        y: Double,
        width: Double,
        height: Double? = nil,
        angle: Double = 0,
        time: Double = 0,
        force: Double = 1,
        altitude: Double = Self.upright,
        opacity: Double = 1,
        spread: Double = 1,
        threshold: Double = 0,
        jitter: Double = 0
    ) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height ?? width
        self.angle = angle
        self.time = time
        self.force = force
        self.altitude = altitude
        self.opacity = opacity
        self.spread = spread
        self.threshold = threshold
        self.jitter = jitter
    }
}
