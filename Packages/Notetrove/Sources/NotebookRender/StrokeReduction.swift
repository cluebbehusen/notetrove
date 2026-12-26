import Foundation
import NotebookFormat

/// Leaves out what never changes how a finished stroke looks. See section 6.5 of the specification.
enum StrokeReduction {
    private static let forceStep = 0.05
    private static let widthStep = 0.01

    static func reduce(_ points: [StrokePoint], ink: Ink) -> [StrokePoint] {
        let count = Double(points.count)
        let altitude = points.reduce(0) { $0 + $1.altitude } / count
        let angles = continuous(points.map(\.angle))
        let angle = (angles.reduce(0, +) / count).remainder(dividingBy: 2 * .pi)
        return zip(points, angles).map { point, ownAngle in
            var point = point
            point.force = round(point.force, to: forceStep)
            point.altitude = altitude
            point.angle = ink == .pen || ink == .monoline ? angle : ownAngle
            if !ink.isGrainy, ink != .marker {
                point.width = round(point.width, to: widthStep)
                point.height = round(point.height, to: widthStep)
            }
            return point
        }
    }

    /// Angles that go on past π instead of jumping by a full turn. The mean and the values between two points would
    /// otherwise point in the opposite direction.
    static func continuous(_ angles: [Double]) -> [Double] {
        var turns = 0.0
        var previous: Double?
        return angles.map { angle in
            if let previous, abs(angle - previous) > .pi {
                turns += angle > previous ? -2 * .pi : 2 * .pi
            }
            previous = angle
            return angle + turns
        }
    }

    private static func round(_ value: Double, to step: Double) -> Double {
        (value / step).rounded() * step
    }
}
