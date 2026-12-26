/// What a page looks like before anything is written on it.
public struct Background: Hashable, Sendable {
    public struct Pattern: Hashable, Sendable {
        public enum Kind: String, Sendable {
            case blank, ruled, grid, dots
        }

        public var kind: Kind
        /// The distance between lines or dots.
        public var spacing: Double
        public var origin: PagePoint
        public var color: PageColor
        /// The width of lines, or the diameter of dots.
        public var width: Double
        /// The position of a vertical line, whatever the kind.
        public var margin: Double?
        public var marginColor: PageColor

        public init(
            kind: Kind,
            spacing: Double = 24,
            origin: PagePoint = PagePoint(x: 0, y: 0),
            color: PageColor = PageColor(rgba: 0xC9D3_E0FF),
            width: Double? = nil,
            margin: Double? = nil,
            marginColor: PageColor = PageColor(rgba: 0xE8A5_A5FF)
        ) {
            self.kind = kind
            self.spacing = spacing
            self.origin = origin
            self.color = color
            self.width = width ?? (kind == .dots ? 1.4 : 0.5)
            self.margin = margin
            self.marginColor = marginColor
        }
    }

    /// A page of a PDF, or an image, that is stretched to fill `rect`.
    public struct Asset: Hashable, Sendable {
        public var file: AssetName
        public var page: Int
        /// The whole page if this is `nil`.
        public var rect: PageRect?

        public init(file: AssetName, page: Int = 1, rect: PageRect? = nil) {
            self.file = file
            self.page = page
            self.rect = rect
        }
    }

    public var color: PageColor
    public var asset: Asset?
    public var pattern: Pattern

    public init(color: PageColor = .white, asset: Asset? = nil, pattern: Pattern = Pattern(kind: .blank)) {
        self.color = color
        self.asset = asset
        self.pattern = pattern
    }
}

/// The name of a file in `assets`: the SHA-256 of its contents, and an extension.
public struct AssetName: Hashable, Sendable {
    public let text: String

    /// `nil` if the text could be anything else, such as a path to another folder.
    public init?(_ text: String) {
        let parts = text.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
        guard parts.count == 2, parts[0].count == 64, (1...8).contains(parts[1].count),
            parts[0].allSatisfy({ digits.contains($0) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0) }),
            parts[1].allSatisfy({ digits.contains($0) || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) })
        else { return nil }
        self.text = text
    }
}

extension Background {
    init(_ json: JSONValue) throws(DamageError) {
        let fields = try FieldReader(json, name: "background")
        self.init(
            color: try fields.color("color") ?? .white,
            asset: try fields.optional("asset", Asset.init),
            pattern: try fields.optional("pattern", Pattern.init) ?? Pattern(kind: .blank)
        )
    }

    var json: JSONValue {
        var fields: JSONObject = ["color": .string(color.text)]
        fields["asset"] = asset?.json
        fields["pattern"] = pattern.kind == .blank && pattern.margin == nil ? nil : pattern.json
        return .object(fields)
    }
}

extension Background.Asset {
    fileprivate init(_ json: JSONValue) throws(DamageError) {
        let fields = try FieldReader(json, name: "background.asset")
        guard let file = json.object?["file"]?.string.flatMap(AssetName.init) else { throw fields.error("file") }
        self.init(
            file: file,
            page: try fields.integer("page", in: 1...100_000) ?? 1,
            rect: try fields.optional("rect") { json throws(DamageError) in
                guard let rect = PageRect(json) else { throw fields.error("rect") }
                return rect
            }
        )
    }

    fileprivate var json: JSONValue {
        var fields: JSONObject = ["file": .string(file.text)]
        fields["page"] = page == 1 ? nil : JSONValue(page)
        fields["rect"] = rect.map { JSONValue([.number($0.x), .number($0.y), .number($0.width), .number($0.height)]) }
        return .object(fields)
    }
}

extension Background.Pattern {
    fileprivate init(_ json: JSONValue) throws(DamageError) {
        let fields = try FieldReader(json, name: "background.pattern")
        let origin = try fields.optional("origin") { json throws(DamageError) in
            guard let numbers = json.coordinates(count: 2) else { throw fields.error("origin") }
            return PagePoint(x: numbers[0], y: numbers[1])
        }
        self.init(
            kind: json.object?["type"]?.string.flatMap(Kind.init) ?? .blank,
            spacing: try fields.number("spacing", in: 1...JSONValue.largestCoordinate) ?? 24,
            origin: origin ?? PagePoint(x: 0, y: 0),
            color: try fields.color("color") ?? PageColor(rgba: 0xC9D3_E0FF),
            width: try fields.number("width", in: 0...JSONValue.largestCoordinate),
            margin: try fields.number("margin", in: -JSONValue.largestCoordinate...JSONValue.largestCoordinate),
            marginColor: try fields.color("marginColor") ?? PageColor(rgba: 0xE8A5_A5FF)
        )
    }

    fileprivate var json: JSONValue {
        var fields: JSONObject = [
            "type": .string(kind.rawValue), "spacing": .number(spacing),
            "origin": JSONValue([.number(origin.x), .number(origin.y)]), "color": .string(color.text),
            "width": .number(width),
        ]
        fields["margin"] = margin.map { .number($0) }
        fields["marginColor"] = margin == nil ? nil : .string(marginColor.text)
        return .object(fields)
    }
}
