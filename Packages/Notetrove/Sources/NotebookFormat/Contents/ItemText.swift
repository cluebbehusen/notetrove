/// Typed text in a shape or on a connector, with its finished layout. See section 7 of the specification.
public struct ItemText: Hashable, Sendable {
    public enum Font: String, CaseIterable, Sendable {
        case sans, serif, mono, rounded
    }

    public struct Run: Hashable, Sendable {
        public let text: String
        /// `nil` if the style of the paragraph decides.
        public let isBold: Bool?
        public let isItalic: Bool
        public let isUnderlined: Bool
        public let isStruck: Bool
        public let color: PageColor?
        public let font: Font?
    }

    public struct Paragraph: Hashable, Sendable {
        public enum Style: String, CaseIterable, Sendable {
            case body, heading, subheading, caption, code
        }

        public let runs: [Run]
        public let style: Style

        /// The text as code points, which is how lines refer to it.
        public var characters: [Unicode.Scalar] {
            runs.flatMap { Array($0.text.unicodeScalars) }
        }
    }

    /// A line as it is drawn.
    public struct Line: Hashable, Sendable {
        fileprivate var fields: JSONObject
        /// The place of the paragraph in the text.
        public let paragraph: Int
        /// The code points of the paragraph.
        public let range: Range<Int>
        public fileprivate(set) var x: Double
        public fileprivate(set) var baseline: Double
        public fileprivate(set) var width: Double
        /// `nil` for the size of the text.
        public fileprivate(set) var size: Double?
        /// For example a bullet, left of the line.
        public let marker: String?
    }

    public private(set) var fields: JSONObject
    public private(set) var size: Double
    public let font: Font
    public let color: PageColor
    public let paragraphs: [Paragraph]
    public private(set) var lines: [Line]

    private static let sizes = 0.1...10_000

    /// `nil` if something is missing or invalid, because then a part of the text could not be seen.
    init?(_ json: JSONValue) {
        guard let fields = json.object,
            let paragraphs = fields["paragraphs"]?.all(Paragraph.init),
            let lines = fields["lines"]?.all(Line.init), Self.areComplete(lines, for: paragraphs),
            let size = fields["size"].map(\.number) ?? 15, Self.sizes.contains(size),
            let color = fields["color"].map({ $0.string.flatMap(PageColor.init) }) ?? .black
        else { return nil }
        self.fields = fields
        self.size = size
        self.color = color
        self.paragraphs = paragraphs
        self.lines = lines
        font = fields["font"]?.string.flatMap(Font.init) ?? .sans
    }

    /// Whether every character is in one line. Only spaces at which a line was broken are in none.
    private static func areComplete(_ lines: [Line], for paragraphs: [Paragraph]) -> Bool {
        guard lines.allSatisfy({ paragraphs.indices.contains($0.paragraph) && sizes.contains($0.size ?? 15) }) else {
            return false
        }
        let linesOfParagraphs = Dictionary(grouping: lines, by: \.paragraph)
        return paragraphs.enumerated().allSatisfy { index, paragraph in
            let characters = paragraph.characters
            var position = 0
            for line in linesOfParagraphs[index, default: []] {
                guard line.range.lowerBound >= position, line.range.upperBound <= characters.count,
                    characters[position..<line.range.lowerBound].allSatisfy(\.properties.isWhitespace),
                    line.width > 0 || characters[line.range].allSatisfy(\.properties.isWhitespace)
                else { return false }
                position = line.range.upperBound
            }
            return characters[position...].allSatisfy(\.properties.isWhitespace)
        }
    }

    /// The same text at another place. The transform moves and scales, and doesn't turn.
    public func moved(by transform: PageTransform) -> ItemText {
        var text = self
        text.lines = lines.map { $0.moved(by: transform) }
        text.fields["lines"] = JSONValue(text.lines.map { .object($0.fields) })
        if transform.a != 1 {
            text.size *= transform.a
            text.fields["size"] = .rounded(text.size)
        }
        return text
    }

    /// The text without its layout, for people who can't see it.
    public var plainText: String {
        paragraphs.map { $0.runs.map(\.text).joined() }.joined(separator: "\n")
    }
}

extension ItemText.Run {
    fileprivate init?(_ json: JSONValue) {
        guard let fields = json.object, let text = fields["text"]?.string, !text.contains(where: \.isNewline) else {
            return nil
        }
        self.init(
            text: text,
            isBold: fields["bold"].map { $0 == .bool(true) },
            isItalic: fields["italic"] == .bool(true),
            isUnderlined: fields["underline"] == .bool(true) || fields["link"]?.string != nil,
            isStruck: fields["strike"] == .bool(true),
            color: fields["color"]?.string.flatMap(PageColor.init),
            font: fields["font"]?.string.flatMap(ItemText.Font.init)
        )
    }
}

extension ItemText.Paragraph {
    fileprivate init?(_ json: JSONValue) {
        guard let fields = json.object, let runs = fields["runs"]?.all(ItemText.Run.init) else { return nil }
        self.init(
            runs: runs,
            style: fields["style"]?.string.flatMap(Style.init) ?? .body
        )
    }
}

extension ItemText.Line {
    fileprivate init?(_ json: JSONValue) {
        guard let fields = json.object, let paragraph = fields["p"]?.integer,
            let from = fields["from"]?.integer, let to = fields["to"]?.integer, 0 <= from, from <= to,
            let position = JSONValue([fields["x"] ?? .null, fields["baseline"] ?? .null, fields["width"] ?? .null])
                .coordinates(count: 3),
            (fields["size"] == nil) == (fields["size"]?.number == nil),
            (fields["marker"] == nil) == (fields["marker"]?.string == nil)
        else { return nil }
        self.init(
            fields: fields,
            paragraph: paragraph,
            range: from..<to,
            x: position[0],
            baseline: position[1],
            width: position[2],
            size: fields["size"]?.number,
            marker: fields["marker"]?.string
        )
    }
}

extension ItemText.Line {
    fileprivate func moved(by transform: PageTransform) -> Self {
        var line = self
        let place = transform.applied(to: PagePoint(x: x, y: baseline))
        (line.x, line.baseline) = (place.x, place.y)
        line.fields["x"] = .rounded(place.x)
        line.fields["baseline"] = .rounded(place.y)
        if transform.a != 1 {
            line.width *= transform.a
            line.size = size.map { $0 * transform.a }
            line.fields["width"] = .rounded(line.width)
            line.fields["size"] = line.size.map(JSONValue.rounded)
        }
        return line
    }
}

extension JSONValue {
    /// Every element read in the same way, or `nil` if this isn't an array or if one of them can't be read.
    fileprivate func all<Value>(_ read: (JSONValue) -> Value?) -> [Value]? {
        guard let elements else { return nil }
        let values = elements.compactMap(read)
        return values.count == elements.count ? values : nil
    }
}
