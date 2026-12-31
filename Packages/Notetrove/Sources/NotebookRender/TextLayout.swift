public import CoreText
import Foundation
public import NotebookFormat
public import NotebookGeometry

extension ItemText {
    private static let indentWidth = 20.0

    /// The same text in lines of at most this width, in the middle of a point.
    ///
    /// List markers stay as other software has made them. A new layout only moves them.
    func laidOut(width: Double, around center: PagePoint) -> ItemText {
        var rows: [Row] = []
        for (index, paragraph) in paragraphs.enumerated() {
            rows += self.rows(of: paragraph, index, width: width)
        }
        let height = rows.reduce(0) { $0 + $1.size * Self.lineHeight }
        var top = center.y - height / 2
        var named: Set<Int> = []
        return withLines(
            rows.compactMap { row in
                defer { top += row.size * Self.lineHeight }
                let marker = named.insert(row.paragraph).inserted ? paragraphs[row.paragraph].marker : nil
                guard !row.range.isEmpty || marker != nil else { return nil }
                return Line(
                    paragraph: row.paragraph,
                    range: row.range,
                    x: center.x - width / 2 + row.x,
                    baseline: top + (Self.lineHeight / 2 + Self.baselineShift) * row.size,
                    width: row.width,
                    size: row.size == size ? nil : row.size,
                    marker: marker
                )
            }
        )
    }

    /// How much room the text needs in lines of this width.
    func height(width: Double) -> Double {
        paragraphs.enumerated().flatMap { rows(of: $1, $0, width: width) }.reduce(0) { $0 + $1.size * Self.lineHeight }
    }

    private struct Row {
        let paragraph: Int
        let range: Range<Int>
        let x: Double
        let width: Double
        let size: Double
    }

    /// An empty paragraph takes up a row without characters.
    private func rows(of paragraph: Paragraph, _ index: Int, width: Double) -> [Row] {
        // The format allows nothing smaller or larger.
        let size = min(max(size * paragraph.style.scale, 0.1), 10_000)
        let setting = setting(of: paragraph, size: size, isDark: false)
        let indent = min(Double(paragraph.indent) * Self.indentWidth, width / 2)
        let room = width - indent
        let characters = paragraph.characters
        var rows: [Row] = []
        var start = 0
        while start < characters.count {
            let place = setting.places[start]
            let count = CTTypesetterSuggestLineBreak(setting.typesetter, place, room)
            let next = max(setting.places.firstIndex { $0 >= place + count } ?? characters.count, start + 1)
            var end = next
            while end > start, characters[end - 1].properties.isWhitespace { end -= 1 }
            let line = CTTypesetterCreateLine(
                setting.typesetter,
                CFRange(location: place, length: setting.places[max(end, start)] - place)
            )
            let natural = end > start ? CTLineGetTypographicBounds(line, nil, nil, nil) : 0
            let rest = max(room - natural, 0)
            let shift = [Paragraph.Alignment.start: 0, .center: rest / 2, .end: rest][paragraph.alignment, default: 0]
            // A character without any width has to have one in the file, because it could be missing otherwise.
            let stored = max(natural, 0.001)
            rows.append(Row(paragraph: index, range: start..<end, x: indent + shift, width: stored, size: size))
            start = next
        }
        return rows.isEmpty ? [Row(paragraph: index, range: 0..<0, x: 0, width: 0, size: size)] : rows
    }
}

extension ItemText.Paragraph.Style {
    fileprivate var scale: Double {
        switch self {
        case .heading: 1.35
        case .subheading: 1.1
        case .caption: 0.8
        case .body, .code: 1
        }
    }
}

extension ItemText {
    /// The usual font of the text, for typing it.
    public func typingFont(size: Double) -> CTFont {
        font.font(size: size, isBold: false, isItalic: false)
    }

    public func color(isDark: Bool) -> CGColor {
        (isDark ? color.asDarkInk : color).cgColor
    }
}

extension PageShape {
    /// With this text laid out in the middle. The shape gets taller if there isn't enough room, and `side` moves then.
    public func labeled(_ text: ItemText?, moving side: ResizeHandle = .bottom) -> PageShape {
        var shape = self
        shape.label = nil
        guard let text, !text.isBlank else { return shape }
        shape = shape.widened(for: text)
        shape = shape.fitting(textHeight: text.height(width: shape.textArea.width), moving: side)
        shape.label = text.laidOut(width: shape.textArea.width, around: shape.textArea.center)
        return shape
    }
}

extension PageConnector {
    /// In a longer line, it would be hard to see what the text belongs to.
    public static let widestText = 180.0

    /// With this text beside the middle of the line.
    public func labeled(_ text: ItemText?) -> PageConnector {
        var connector = self
        connector.label = nil
        guard let text, !text.isBlank else { return connector }
        let label = text.laidOut(width: Self.widestText, around: PagePoint(x: 0, y: 0))
        guard let box = label.textBox else { return connector }
        let way = textCenter(width: box.width, height: box.height) - box.center
        connector.label = label.moved(by: .translation(x: way.x, y: way.y))
        return connector
    }
}
