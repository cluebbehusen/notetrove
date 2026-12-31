/// Typed text in a shape or on a connector, with its finished layout. See section 7 of the specification.
public struct ItemText: Hashable, Sendable {
    public enum Font: String, CaseIterable, Sendable {
        case sans, serif, mono, rounded
    }

    public struct Run: Hashable, Sendable {
        fileprivate let fields: JSONObject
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

        public enum Alignment: String, CaseIterable, Sendable {
            case start, center, end
        }

        fileprivate let fields: JSONObject
        public let runs: [Run]
        public let style: Style
        public let alignment: Alignment
        /// How many levels it is moved in. A list is one more.
        public let indent: Int
        /// For example a bullet. It is stored with the first line, and only other software makes new ones.
        public fileprivate(set) var marker: String?

        public var text: String { runs.map(\.text).joined() }

        /// The text as code points, which is how lines refer to it.
        public var characters: [Unicode.Scalar] { Array(text.unicodeScalars) }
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
    public private(set) var font: Font
    public private(set) var color: PageColor
    public private(set) var paragraphs: [Paragraph]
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
        self.paragraphs = paragraphs.marked(by: lines)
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
        paragraphs.map(\.text).joined(separator: "\n")
    }
}

extension ItemText.Run {
    fileprivate init?(_ json: JSONValue) {
        guard let fields = json.object, let text = fields["text"]?.string, !text.contains(where: \.isNewline) else {
            return nil
        }
        self.init(fields: fields, text: text)
    }

    fileprivate init(fields: JSONObject, text: String) {
        self.init(
            fields: fields,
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
    fileprivate init(fields: JSONObject, runs: [ItemText.Run]) {
        self.fields = fields
        self.runs = runs
        style = fields["style"]?.string.flatMap(Style.init) ?? .body
        alignment = fields["align"]?.string.flatMap(Alignment.init) ?? .start
        indent = max(fields["indent"]?.integer ?? 0, 0) + (fields["list"] == nil ? 0 : 1)
    }

    fileprivate init?(_ json: JSONValue) {
        guard let fields = json.object, let runs = fields["runs"]?.all(ItemText.Run.init) else { return nil }
        self.init(fields: fields, runs: runs)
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

// MARK: - Editing

extension ItemText {
    /// A new text in the middle of something. It can't be seen until it has lines.
    public init(_ text: String, size: Double = 15, color: PageColor) {
        fields = [
            "size": .rounded(size), "color": .string(color.text), "paragraphs": JSONValue([]), "lines": JSONValue([]),
        ]
        self.size = size
        self.color = color
        font = .sans
        paragraphs = []
        lines = []
        self = changed(to: text)
    }

    /// Whether there is nothing to see. The entry of a list can be only its marker.
    public var isBlank: Bool {
        paragraphs.allSatisfy { $0.marker == nil && $0.characters.allSatisfy(\.properties.isWhitespace) }
    }

    /// The same text with other words, and without lines. Every line break begins a paragraph. Those that stay the same keep
    /// everything, and the others the look that they begin with.
    public func changed(to text: String) -> ItemText {
        let new = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let difference = new.difference(from: paragraphs.map(\.text))
        let gone = Set(difference.removals.map(\.offset))
        let added = Set(difference.insertions.map(\.offset))
        var result = self
        result.paragraphs = []
        var place = 0
        for (index, text) in new.enumerated() {
            if !added.contains(index) {
                while gone.contains(place) { place += 1 }
                result.paragraphs.append(paragraphs[place])
                place += 1
            } else if gone.contains(place) {
                result.paragraphs.append(paragraphs[place].changed(to: text))
                place += 1
            } else {
                result.paragraphs.append((result.paragraphs.last ?? .centered).changed(to: text, isNew: true))
            }
        }
        result.fields["paragraphs"] = JSONValue(result.paragraphs.map { .object($0.fields) })
        result.lines = []
        result.fields["lines"] = JSONValue([])
        return result
    }

    /// The same text with a finished layout.
    public func withLines(_ lines: [Line]) -> ItemText {
        var text = self
        text.lines = lines
        text.paragraphs = paragraphs.marked(by: lines)
        text.fields["lines"] = JSONValue(lines.map { .object($0.fields) })
        return text
    }
}

extension [ItemText.Paragraph] {
    fileprivate func marked(by lines: [ItemText.Line]) -> Self {
        var paragraphs = self
        for line in lines.reversed() { paragraphs[line.paragraph].marker = line.marker }
        return paragraphs
    }
}

extension CollectionDifference.Change {
    fileprivate var offset: Int {
        switch self {
        case .insert(let offset, _, _), .remove(let offset, _, _): offset
        }
    }
}

extension ItemText.Paragraph {
    fileprivate static let centered = Self(fields: ["align": .string("center")], runs: [])

    fileprivate func changed(to text: String, isNew: Bool = false) -> Self {
        var fields = fields
        // It isn't one of the points of a list just because it comes after one.
        for field in isNew ? ["list", "checked"] : [] { fields[field] = nil }
        var run = runs.first?.fields ?? [:]
        run["text"] = .string(text)
        let runs = text.isEmpty ? [] : [ItemText.Run(fields: run, text: text)]
        fields["runs"] = JSONValue(runs.map { .object($0.fields) })
        var paragraph = Self(fields: fields, runs: runs)
        paragraph.marker = isNew ? nil : marker
        return paragraph
    }
}

extension ItemText.Line {
    public init(
        paragraph: Int,
        range: Range<Int>,
        x: Double,
        baseline: Double,
        width: Double,
        size: Double? = nil,
        marker: String? = nil
    ) {
        var fields: JSONObject = [
            "p": .number(Double(paragraph)), "from": .number(Double(range.lowerBound)),
            "to": .number(Double(range.upperBound)), "x": .rounded(x), "baseline": .rounded(baseline),
            "width": .rounded(width),
        ]
        fields["size"] = size.map(JSONValue.rounded)
        fields["marker"] = marker.map(JSONValue.string)
        self.init(
            fields: fields,
            paragraph: paragraph,
            range: range,
            x: x,
            baseline: baseline,
            width: width,
            size: size,
            marker: marker
        )
    }
}
