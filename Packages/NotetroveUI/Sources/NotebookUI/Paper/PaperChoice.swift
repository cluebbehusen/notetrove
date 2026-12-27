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
    /// In points, exactly as someone has entered it. While they are typing, it can have any value.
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
        case .custom:
            let paper = settled
            return PaperSize(width: paper.customWidth.rounded(), height: paper.customHeight.rounded())
        }
        return isLandscape ? size.turned : size
    }

    // MARK: Custom sizes

    /// Every page is drawn as one image, and all are equally wide on the screen. How much memory one takes depends on its
    /// shape.
    private static let greatestRatio = 4.0

    /// The same paper with sides that are allowed, whatever is being typed.
    var settled: PaperChoice {
        let lengths = PaperUnit.centimeters.lengths.lowerBound...PaperUnit.inches.lengths.upperBound
        let width = lengths.nearest(to: customWidth)
        let height = lengths.nearest(to: customHeight)
        var paper = self
        paper.customWidth = max(width, height / Self.greatestRatio)
        paper.customHeight = max(height, width / Self.greatestRatio)
        return paper
    }

    /// Takes the nearest width that is allowed. The height follows if the page would be too long or too wide.
    mutating func settleWidth(in unit: PaperUnit) {
        customWidth = unit.lengths.nearest(to: customWidth)
        customHeight = (customWidth / Self.greatestRatio...customWidth * Self.greatestRatio).nearest(to: customHeight)
    }

    /// The same for the height, and the width follows.
    mutating func settleHeight(in unit: PaperUnit) {
        customHeight = unit.lengths.nearest(to: customHeight)
        customWidth = (customHeight / Self.greatestRatio...customHeight * Self.greatestRatio).nearest(to: customWidth)
    }
}

/// Inches or centimeters, whatever is usual in the region.
nonisolated struct PaperUnit {
    let name: String
    /// How many points it has.
    let points: Double
    /// How long a side can be, in points.
    let lengths: ClosedRange<Double>

    static let inches = PaperUnit(name: "in", points: 72, sides: 2...40)
    static let centimeters = PaperUnit(name: "cm", points: 72 / 2.54, sides: 5...100)

    private init(name: String, points: Double, sides: ClosedRange<Double>) {
        self.name = name
        self.points = points
        lengths = sides.lowerBound * points...sides.upperBound * points
    }

    static func usual(in locale: Locale) -> PaperUnit {
        locale.measurementSystem == .us ? .inches : .centimeters
    }
}

nonisolated extension ClosedRange<Double> {
    fileprivate func nearest(to value: Double) -> Double {
        // A number field accepts "NaN".
        value.isNaN ? lowerBound : Swift.min(Swift.max(value, lowerBound), upperBound)
    }
}
