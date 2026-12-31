public import CoreGraphics
import CoreText
import Foundation
public import NotebookFormat
import NotebookGeometry

extension ItemText {
    /// How far a list marker ends before its line.
    private static let markerGap = 6.0

    /// A paragraph in one size, ready to be divided into lines.
    struct Setting {
        let typesetter: CTTypesetter
        /// Lines count code points, and Core Text counts in UTF-16.
        let places: [Int]
    }

    /// A line that can be drawn.
    private struct Row {
        let text: CTLine
        let place: CGPoint
        /// How wide it has to be, which may have been measured with another font.
        let width: Double
        let size: Double

        /// Leads from the coordinates of the letters to those of the page. The line is stretched to its width, so that
        /// everything around fits.
        var transform: CGAffineTransform {
            let natural = CTLineGetTypographicBounds(text, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(text)
            let stretch = natural > 0 && width > 0 ? width / natural : 1
            return CGAffineTransform(a: stretch, b: 0, c: 0, d: -1, tx: place.x, ty: place.y)
        }
    }

    /// Draws every line where it is stored, into a context with page coordinates.
    func draw(isDark: Bool, in context: CGContext) {
        for row in rows(isDark: isDark) {
            context.saveGState()
            context.concatenate(row.transform)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(row.text, context)
            strike(row.text, size: row.size, in: context)
            context.restoreGState()
        }
    }

    private func rows(isDark: Bool) -> [Row] {
        // A line on its own could have another direction than in its paragraph, so it is made from the whole text.
        var settings: [Int: [Double: Setting]] = [:]
        return lines.flatMap { line -> [Row] in
            let paragraph = paragraphs[line.paragraph]
            let size = line.size ?? size * (paragraph.style == .caption ? 0.8 : 1)
            let setting = settings[line.paragraph]?[size] ?? setting(of: paragraph, size: size, isDark: isDark)
            settings[line.paragraph, default: [:]][size] = setting
            var rows: [Row] = []
            let start = setting.places[line.range.lowerBound]
            let range = CFRange(location: start, length: setting.places[line.range.upperBound] - start)
            // A length of zero would stand for the rest of the text.
            if range.length > 0 {
                let text = CTTypesetterCreateLine(setting.typesetter, range)
                rows.append(Row(text: text, place: CGPoint(x: line.x, y: line.baseline), width: line.width, size: size))
            }
            if let marker = line.marker {
                let attributes = attributes(nil, paragraph, size, isDark)
                let text = CTLineCreateWithAttributedString(NSAttributedString(string: marker, attributes: attributes))
                let width = CTLineGetTypographicBounds(text, nil, nil, nil)
                let place = CGPoint(x: line.x - Self.markerGap - width, y: line.baseline)
                rows.append(Row(text: text, place: place, width: width, size: size))
            }
            return rows
        }
    }

    func setting(of paragraph: Paragraph, size: Double, isDark: Bool) -> Setting {
        let text = paragraph.runs.reduce(into: NSMutableAttributedString()) { text, run in
            text.append(NSAttributedString(string: run.text, attributes: attributes(run, paragraph, size, isDark)))
        }
        return Setting(
            typesetter: CTTypesetterCreateWithAttributedString(text),
            places: paragraph.characters.reduce(into: [0]) { $0.append($0[$0.count - 1] + UTF16.width($1)) }
        )
    }

    /// Core Text underlines by itself, and leaves this to others.
    private func strike(_ line: CTLine, size: Double, in context: CGContext) {
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard attributes[NSAttributedString.Key.isStruck] != nil,
                let color = attributes[kCTForegroundColorAttributeName]
            else { continue }
            var start = CGPoint.zero
            CTRunGetPositions(run, CFRange(location: 0, length: 1), &start)
            let width = CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), nil, nil, nil)
            // swiftlint:disable:next force_cast - Core Foundation has no conditional casts, and it is set below.
            context.setFillColor(color as! CGColor)
            context.fill(CGRect(x: start.x, y: size * 0.24, width: width, height: size * 0.07))
        }
    }

    /// Without a run, for a list marker.
    private func attributes(
        _ run: Run?,
        _ paragraph: Paragraph,
        _ size: Double,
        _ isDark: Bool
    ) -> [NSAttributedString.Key: Any] {
        let color = run?.color ?? color
        let isHeading = paragraph.style == .heading || paragraph.style == .subheading
        let font = run?.font ?? (paragraph.style == .code ? .mono : font)
        var attributes: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font.font(
                size: size,
                isBold: run?.isBold ?? isHeading,
                isItalic: run?.isItalic == true
            ),
            .init(kCTForegroundColorAttributeName as String): (isDark ? color.asDarkInk : color).cgColor,
        ]
        if run?.isUnderlined == true {
            attributes[.init(kCTUnderlineStyleAttributeName as String)] = CTUnderlineStyle.single.rawValue
        }
        if run?.isStruck == true {
            attributes[.isStruck] = true
        }
        return attributes
    }
}

extension PageItem {
    private static let mostPixels: CGFloat = 4_000_000

    /// A picture of its label, and its place on the page. For showing the label while it moves.
    public func labelPicture(scale: CGFloat, isDark: Bool) -> (image: CGImage, place: CGRect)? {
        guard let label = shape?.label ?? connector?.label, let bounds = label.bounds else { return nil }
        let turn = CGAffineTransform(shape?.turn ?? .identity)
        let place = CGRect(bounds).applying(turn)
        // A long text at a high zoom would take too much memory and time.
        let scale = min(scale, (Self.mostPixels / (place.width * place.height)).squareRoot())
        guard let context = PagePicture.context(for: place, scale: scale) else { return nil }
        context.concatenate(turn)
        label.draw(isDark: isDark, in: context)
        return context.makeImage().map { ($0, place) }
    }
}

extension NSAttributedString.Key {
    fileprivate static let isStruck = NSAttributedString.Key("isStruck")
}
