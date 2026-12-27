import Foundation
import NotebookEditing
import NotebookFormat

/// The paper that someone has chosen for a new page or notebook.
nonisolated struct PaperChoice: Codable, Hashable {
    enum Format: String, Codable, CaseIterable {
        case letter, legal, tabloid, a3, a4, a5, custom
    }

    var pattern = Pattern.ruled
    var format: Format
    var isLandscape = false
    /// In points, exactly as someone has entered it.
    var customWidth: Double
    var customHeight: Double

    /// The names under which patterns are stored are those of the file format.
    enum Pattern: String, Codable, CaseIterable {
        case ruled, grid, dots, blank

        var kind: Background.Pattern.Kind { Background.Pattern.Kind(rawValue: rawValue) ?? .blank }
    }

    init(in locale: Locale = .current) {
        let usual = PaperSize.usual(in: locale)
        format = usual == .letter ? .letter : .a4
        customWidth = usual.width
        customHeight = usual.height
    }

    var size: PaperSize {
        let size: PaperSize
        switch format {
        case .letter: size = .letter
        case .legal: size = .legal
        case .tabloid: size = .tabloid
        case .a3: size = .a3
        case .a4: size = .a4
        case .a5: size = .a5
        case .custom: return PaperSize(width: customWidth.rounded(), height: customHeight.rounded())
        }
        return isLandscape ? size.turned : size
    }

    // MARK: Custom sizes

    /// Every page is drawn as one image, and all are equally wide on the screen. How much memory one takes depends on its
    /// shape.
    private static let greatestRatio = 4.0

    /// Takes the nearest length that is allowed. The height follows if the page would be too long or too wide.
    mutating func setWidth(_ length: Double, in unit: PaperUnit) {
        customWidth = unit.nearest(length)
        customHeight = min(max(customHeight, customWidth / Self.greatestRatio), customWidth * Self.greatestRatio)
    }

    /// The same for the height, and the width follows.
    mutating func setHeight(_ length: Double, in unit: PaperUnit) {
        customHeight = unit.nearest(length)
        customWidth = min(max(customWidth, customHeight / Self.greatestRatio), customHeight * Self.greatestRatio)
    }
}

/// Inches or centimeters, whatever is usual in the region.
nonisolated struct PaperUnit {
    let name: String
    /// How many points it has.
    let points: Double
    let sides: ClosedRange<Double>

    static let inches = PaperUnit(name: "in", points: 72, sides: 2...40)
    static let centimeters = PaperUnit(name: "cm", points: 72 / 2.54, sides: 5...100)

    /// The nearest length that a side can have, in points.
    func nearest(_ length: Double) -> Double {
        // A number field accepts "NaN".
        guard !length.isNaN else { return sides.lowerBound * points }
        return min(max(length, sides.lowerBound), sides.upperBound) * points
    }

    static func usual(in locale: Locale) -> PaperUnit {
        locale.measurementSystem == .us ? .inches : .centimeters
    }
}
