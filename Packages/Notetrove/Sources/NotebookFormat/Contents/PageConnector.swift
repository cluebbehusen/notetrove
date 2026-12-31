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
    public let from: End
    public let to: End
    public let route: Route
    /// Points that the route has to pass through.
    public let bends: [PagePoint]
    public let stroke: LineStyle
    public let start: Head
    public let end: Head
    /// The finished line.
    public let path: PathData
    public let label: ItemText?
    public var isLocked: Bool { fields["locked"] == .bool(true) }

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
}

extension PageConnector.End {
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
