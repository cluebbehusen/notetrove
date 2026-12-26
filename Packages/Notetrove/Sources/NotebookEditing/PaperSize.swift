public import Foundation

/// The size of a page, in points.
public struct PaperSize: Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    public static let letter = PaperSize(width: 612, height: 792)
    public static let legal = PaperSize(width: 612, height: 1008)
    public static let tabloid = PaperSize(width: 792, height: 1224)
    public static let a3 = PaperSize(width: 842, height: 1191)
    public static let a4 = PaperSize(width: 595, height: 842)
    public static let a5 = PaperSize(width: 420, height: 595)

    /// The same paper turned by a quarter.
    public var turned: PaperSize { PaperSize(width: height, height: width) }

    /// Letter where that is usual, and A4 elsewhere.
    public static func usual(in locale: Locale) -> PaperSize {
        let regions: Set<Locale.Region> = [.unitedStates, .canada, .mexico, .philippines, .chile, .colombia]
        return locale.region.map(regions.contains) ?? false ? .letter : .a4
    }

    // MARK: Custom sizes

    /// From 5 centimeters to 40 inches.
    private static let sides = 141.0...2880.0
    /// Pages are drawn as wide as the screen, whatever their size. How much memory one takes depends on its shape.
    private static let greatestRatio = 4.0

    /// Whether someone can choose this size. Pages from elsewhere can have any size that the format allows.
    public var isAllowed: Bool {
        Self.sides.contains(width) && Self.sides.contains(height)
            && max(width, height) <= Self.greatestRatio * min(width, height)
    }
}
