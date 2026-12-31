/// A shape on a page, described in section 8.1 of the specification. It keeps fields that this version doesn't know.
public struct PageShape: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case rectangle(radius: Double)
        case ellipse
        case triangle
        case diamond
        /// With points from 0 to 1 relative to the frame.
        case polygon([PagePoint])
        /// An open line, never filled.
        case polyline([PagePoint])
    }

    public private(set) var id: ItemID
    public private(set) var fields: JSONObject
    public private(set) var kind: Kind

    public var frame: PageRect {
        didSet { fields.change("frame", to: JSONValue(frame)) }
    }

    /// Clockwise around the center of the frame, in degrees.
    public var rotation: Double {
        didSet { fields.change("rotation", to: rotation == 0 ? nil : .rounded(rotation)) }
    }

    public var stroke: LineStyle? {
        didSet { fields.change("stroke", to: stroke?.json(replacing: fields["stroke"])) }
    }

    public var fill: PageColor? {
        didSet {
            var new = fields["fill"]?.object ?? [:]
            new["color"] = fill.map { .string($0.text) }
            fields.change("fill", to: fill == nil ? nil : .object(new))
        }
    }

    /// Its lines have to be where the text is drawn.
    public var label: ItemText? {
        didSet { fields.change("text", to: label.map { .object($0.fields) }) }
    }

    public var isLocked: Bool {
        get { fields["locked"] == .bool(true) }
        set { fields.change("locked", to: newValue ? .bool(true) : nil) }
    }

    public init(id: ItemID = ItemID(), kind: Kind, frame: PageRect, stroke: LineStyle?, fill: PageColor? = nil) {
        self.id = id
        self.kind = kind
        self.frame = frame
        self.stroke = stroke
        self.fill = fill
        rotation = 0
        label = nil
        fields = [
            "type": .string("shape"), "id": .string(id.description), "kind": .string(kind.name),
            "frame": JSONValue(frame),
        ]
        switch kind {
        case .rectangle(let radius) where radius > 0: fields["radius"] = .rounded(radius)
        case .polygon(let points), .polyline(let points):
            fields["points"] = JSONValue(points.map { JSONValue(relative: $0) })
        default: break
        }
        fields["stroke"] = stroke?.json(replacing: nil)
        fields["fill"] = fill.map { .object(["color": .string($0.text)]) }
    }

    /// `nil` if this version doesn't know the kind of shape.
    init?(_ item: JSONObject, id: ItemID) throws(DamageError) {
        let reader = try FieldReader(.object(item), name: "shape \(id)")
        guard let frame = PageRect(item["frame"]), frame.width >= 0, frame.height >= 0 else {
            throw reader.error("frame")
        }
        self.id = id
        self.frame = frame
        fields = item
        guard let kind = try Kind(item, reader) else { return nil }
        self.kind = kind
        rotation = try reader.number("rotation", in: -JSONValue.largestCoordinate...JSONValue.largestCoordinate) ?? 0
        stroke = try reader.lineStyle("stroke")
        fill = try reader.optional("fill") { json throws(DamageError) in
            guard let color = json.object?["color"]?.string.flatMap(PageColor.init) else { throw reader.error("fill") }
            return color
        }
        label = try reader.text("text")
    }

    /// The same shape at another place, with its label. The transform moves and scales, and doesn't turn.
    public func moved(by transform: PageTransform) -> PageShape {
        var shape = self
        let corner = transform.applied(to: PagePoint(x: frame.x, y: frame.y))
        let scale = transform.a
        shape.frame = PageRect(x: corner.x, y: corner.y, width: frame.width * scale, height: frame.height * scale)
        shape.moveLabel(by: transform)
        guard scale != 1 else { return shape }
        shape.stroke?.width *= scale
        if case .rectangle(let radius) = kind, radius > 0 {
            shape.kind = .rectangle(radius: radius * scale)
            shape.fields.change("radius", to: .rounded(radius * scale))
        }
        return shape
    }

    /// The label stays in the middle.
    public func resized(to frame: PageRect) -> PageShape {
        var shape = self
        shape.frame = frame
        let (old, new) = (self.frame, frame)
        shape.moveLabel(
            by: PageTransform(
                a: 1,
                b: 0,
                c: 0,
                d: 1,
                e: new.x + new.width / 2 - old.x - old.width / 2,
                f: new.y + new.height / 2 - old.y - old.height / 2
            )
        )
        return shape
    }

    private mutating func moveLabel(by transform: PageTransform) {
        if let label { self.label = label.moved(by: transform) }
    }

    /// The same shape under another id.
    public func copy(as id: ItemID) -> PageShape {
        var copy = self
        copy.id = id
        copy.fields["id"] = .string(id.description)
        return copy
    }
}

extension PageShape.Kind {
    fileprivate var name: String {
        switch self {
        case .rectangle: "rectangle"
        case .ellipse: "ellipse"
        case .triangle: "triangle"
        case .diamond: "diamond"
        case .polygon: "polygon"
        case .polyline: "polyline"
        }
    }

    fileprivate init?(_ item: JSONObject, _ reader: FieldReader) throws(DamageError) {
        guard let name = item["kind"]?.string else { throw reader.error("kind") }
        switch name {
        case "rectangle":
            self = .rectangle(radius: try reader.number("radius", in: 0...JSONValue.largestCoordinate) ?? 0)
        case "ellipse": self = .ellipse
        case "triangle": self = .triangle
        case "diamond": self = .diamond
        case "polygon": self = .polygon(try Self.points(of: item, reader))
        case "polyline": self = .polyline(try Self.points(of: item, reader))
        default: return nil
        }
    }

    private static func points(of item: JSONObject, _ reader: FieldReader) throws(DamageError) -> [PagePoint] {
        guard let points = item["points"]?.points, points.count > 1,
            points.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) })
        else { throw reader.error("points") }
        return points
    }
}

extension JSONValue {
    /// The points of a list, `nil` if one of them is not a pair of coordinates.
    var points: [PagePoint]? {
        guard let elements else { return nil }
        let points = elements.compactMap { $0.coordinates(count: 2).map { PagePoint(x: $0[0], y: $0[1]) } }
        return points.count == elements.count ? points : nil
    }
}

extension FieldReader {
    func lineStyle(_ field: String) throws(DamageError) -> LineStyle? {
        try optional(field) { json throws(DamageError) in
            guard let style = LineStyle(json) else { throw error(field) }
            return style
        }
    }

    func text(_ field: String) throws(DamageError) -> ItemText? {
        try optional(field) { json throws(DamageError) in
            guard let text = ItemText(json) else { throw error(field) }
            return text
        }
    }
}
