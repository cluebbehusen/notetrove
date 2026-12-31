/// A line or an arrow, described in section 8.2 of the specification. Its ends can be attached to other items.
public struct PageConnector: Hashable, Sendable {
    public enum End: Hashable, Sendable {
        /// At a position from 0 to 1 relative to the frame of an item, turned with it.
        case attached(ItemID, at: PagePoint)
        case free(PagePoint)
    }

    public enum Route: String, CaseIterable, Sendable {
        case straight, curve, orthogonal
    }

    public enum Head: String, CaseIterable, Sendable {
        case none, arrow, triangle, diamond, circle, bar
    }

    public private(set) var id: ItemID
    public private(set) var fields: JSONObject
    public var from: End {
        didSet { if from != oldValue { fields.change("from", to: from.json) } }
    }
    public var to: End {
        didSet { if to != oldValue { fields.change("to", to: to.json) } }
    }
    public var route: Route {
        didSet { fields.change("route", to: .string(route.rawValue)) }
    }
    /// Points that the route has to pass through.
    public private(set) var bends: [PagePoint]
    public var stroke: LineStyle {
        didSet { fields.change("stroke", to: stroke.json(replacing: fields["stroke"])) }
    }
    public var start: Head {
        didSet { fields.change("start", to: start.json) }
    }
    public var end: Head {
        didSet { fields.change("end", to: end.json) }
    }
    /// The finished line. The label keeps its distance to the middle.
    public var path: PathData {
        didSet {
            guard path != oldValue else { return }
            fields.change("path", to: .string(path.text))
            guard let label else { return }
            let distance = path.middle.distance(from: oldValue.middle)
            self.label = label.moved(by: PageTransform(a: 1, b: 0, c: 0, d: 1, e: distance.x, f: distance.y))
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

    /// A straight line. Its path is right as long as both ends are free.
    public init(id: ItemID = ItemID(), from: PagePoint, to: PagePoint, stroke: LineStyle, end: Head = .none) {
        self.id = id
        self.from = .free(from)
        self.to = .free(to)
        self.stroke = stroke
        self.end = end
        start = .none
        route = .straight
        bends = []
        path = PathData([.move(from), .line(to)])
        label = nil
        fields = [
            "type": .string("connector"), "id": .string(id.description), "from": self.from.json, "to": self.to.json,
            "route": .string(route.rawValue), "stroke": stroke.json(replacing: nil), "path": .string(path.text),
        ]
        fields["end"] = end.json
    }

    init(_ item: JSONObject, id: ItemID) throws(DamageError) {
        let reader = try FieldReader(.object(item), name: "connector \(id)")
        guard let path = item["path"]?.string.flatMap(PathData.init), path.isOpenLine else {
            throw reader.error("path")
        }
        guard let stroke = try reader.lineStyle("stroke") else { throw reader.error("stroke") }
        guard let from = item["from"].flatMap(End.init) else { throw reader.error("from") }
        guard let to = item["to"].flatMap(End.init) else { throw reader.error("to") }
        self.id = id
        self.path = path
        self.stroke = stroke
        self.from = from
        self.to = to
        fields = item
        route = item["route"]?.string.flatMap(Route.init) ?? .straight
        start = item["start"]?.string.flatMap(Head.init) ?? .none
        end = item["end"]?.string.flatMap(Head.init) ?? .none
        bends =
            try reader.optional("bends") { json throws(DamageError) in
                guard let points = json.points else { throw reader.error("bends") }
                return points
            } ?? []
        label = try reader.text("text")
    }

    /// The same connector at another place. An end that is attached to an item for which `follows` is false becomes free.
    /// The transform moves and scales, and doesn't turn.
    public func moved(by transform: PageTransform, follows: (ItemID) -> Bool) -> PageConnector {
        var new = self
        let points = path.points
        new.from = from.moved(by: transform, follows: follows, place: points[0])
        new.to = to.moved(by: transform, follows: follows, place: points[points.count - 1])
        if !bends.isEmpty {
            new.bends = bends.map(transform.applied)
            new.fields.change("bends", to: JSONValue(new.bends.map { JSONValue($0) }))
        }
        if transform.a != 1 { new.stroke.width *= transform.a }
        let label = label?.moved(by: transform)
        new.label = nil
        new.path = path.map(transform.applied)
        if let label { new.label = label }
        return new
    }

    /// Lets go of items that no longer exist. The ends stay where they are.
    public func released(from isGone: (ItemID) -> Bool) -> PageConnector {
        moved(by: .identity) { !isGone($0) }
    }

    /// The same connector under another id, attached to other items if those have new names.
    public func copy(as id: ItemID, renaming names: [ItemID: ItemID] = [:]) -> PageConnector {
        var copy = self
        copy.id = id
        copy.fields["id"] = .string(id.description)
        copy.from = from.renamed(names)
        copy.to = to.renamed(names)
        return copy
    }
}

extension PageConnector.Head {
    fileprivate var json: JSONValue? { self == .none ? nil : .string(rawValue) }
}

extension PathData {
    /// Halfway between the first and the last point.
    fileprivate var middle: PagePoint {
        let points = points
        let (start, end) = (points[0], points[points.count - 1])
        return PagePoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
    }
}

extension PagePoint {
    fileprivate func distance(from other: PagePoint) -> PagePoint {
        PagePoint(x: x - other.x, y: y - other.y)
    }
}

extension PageConnector.End {
    /// The item that this end is attached to.
    public var item: ItemID? {
        if case .attached(let item, _) = self { item } else { nil }
    }

    fileprivate var json: JSONValue {
        switch self {
        case .attached(let item, let position):
            .object(["item": .string(item.description), "at": JSONValue(relative: position)])
        case .free(let point): .object(["point": JSONValue(point)])
        }
    }

    fileprivate func moved(by transform: PageTransform, follows: (ItemID) -> Bool, place: PagePoint) -> Self {
        switch self {
        case .attached(let item, _): follows(item) ? self : .free(transform.applied(to: place))
        case .free(let point): .free(transform.applied(to: point))
        }
    }

    fileprivate func renamed(_ names: [ItemID: ItemID]) -> Self {
        guard case .attached(let item, let position) = self, let name = names[item] else { return self }
        return .attached(name, at: position)
    }

    init?(_ json: JSONValue) {
        guard let fields = json.object else { return nil }
        guard let item = fields["item"] else {
            guard let numbers = fields["point"]?.coordinates(count: 2) else { return nil }
            self = .free(PagePoint(x: numbers[0], y: numbers[1]))
            return
        }
        guard let id = item.string.flatMap(ItemID.init), let position = fields["at"]?.coordinates(count: 2),
            position.allSatisfy({ (0...1).contains($0) })
        else { return nil }
        self = .attached(id, at: PagePoint(x: position[0], y: position[1]))
    }
}
