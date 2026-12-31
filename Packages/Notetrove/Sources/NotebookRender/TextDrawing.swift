import CoreText
import Foundation
import NotebookFormat

extension ItemText {
    /// How far a list marker ends before its line.
    private static let markerGap = 6.0

    /// A paragraph in one size, ready to be divided into lines.
    private struct Setting {
        let typesetter: CTTypesetter
        /// Lines count code points, and Core Text counts in UTF-16.
        let places: [Int]
    }

    /// Draws every line where it is stored, into a context with page coordinates.
    func draw(isDark: Bool, in context: CGContext) {
        // A line on its own could have another direction than in its paragraph, so it is made from the whole text.
        var settings: [Int: [Double: Setting]] = [:]
        for line in lines {
            let paragraph = paragraphs[line.paragraph]
            let size = line.size ?? size * (paragraph.style == .caption ? 0.8 : 1)
            let setting = settings[line.paragraph]?[size] ?? setting(of: paragraph, size: size, isDark: isDark)
            settings[line.paragraph, default: [:]][size] = setting
            let start = setting.places[line.range.lowerBound]
            let range = CFRange(location: start, length: setting.places[line.range.upperBound] - start)
            // A length of zero would stand for the rest of the text.
            if range.length > 0 {
                let text = CTTypesetterCreateLine(setting.typesetter, range)
                draw(text, at: CGPoint(x: line.x, y: line.baseline), width: line.width, size: size, in: context)
            }
            if let marker = line.marker {
                let attributes = attributes(nil, paragraph, size, isDark)
                let text = CTLineCreateWithAttributedString(NSAttributedString(string: marker, attributes: attributes))
                let width = CTLineGetTypographicBounds(text, nil, nil, nil)
                let place = CGPoint(x: line.x - Self.markerGap - width, y: line.baseline)
                draw(text, at: place, width: width, size: size, in: context)
            }
        }
    }

    private func setting(of paragraph: Paragraph, size: Double, isDark: Bool) -> Setting {
        let text = paragraph.runs.reduce(into: NSMutableAttributedString()) { text, run in
            text.append(NSAttributedString(string: run.text, attributes: attributes(run, paragraph, size, isDark)))
        }
        return Setting(
            typesetter: CTTypesetterCreateWithAttributedString(text),
            places: paragraph.characters.reduce(into: [0]) { $0.append($0[$0.count - 1] + UTF16.width($1)) }
        )
    }

    /// `width` may have been measured with another font. The line is stretched to it, so that everything around fits.
    private func draw(_ line: CTLine, at place: CGPoint, width: Double, size: Double, in context: CGContext) {
        let natural = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
        context.saveGState()
        context.translateBy(x: place.x, y: place.y)
        context.scaleBy(x: natural > 0 && width > 0 ? width / natural : 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        strike(line, size: size, in: context)
        context.restoreGState()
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

extension NSAttributedString.Key {
    fileprivate static let isStruck = NSAttributedString.Key("isStruck")
}
