/// Items that belong together, described in section 8.4 of the specification. They are drawn at the place of the group.
public struct PageGroup: Hashable, Sendable {
    public private(set) var id: ItemID
    public private(set) var fields: JSONObject
    public private(set) var items: [PageItem]
    /// The same as they are in the file.
    public private(set) var members: [JSONValue]

    public var isLocked: Bool {
        get { fields["locked"] == .bool(true) }
        set { fields.change("locked", to: newValue ? .bool(true) : nil) }
    }

    init(id: ItemID, fields: JSONObject, members: [JSONValue], items: [PageItem]) {
        self.id = id
        self.fields = fields
        self.members = members
        self.items = items
    }

    /// A new group as it is written into a file.
    public static func json(id: ItemID = ItemID(), members: [JSONValue]) -> JSONValue {
        .object(["type": .string("group"), "id": .string(id.description), "items": JSONValue(members)])
    }

    /// The same group with other members. Fields of a member that this version doesn't know stay.
    public func map(_ change: (PageItem) -> PageItem) -> PageGroup {
        var group = self
        group.items = items.map(change)
        guard group.items != items else { return self }
        group.members = zip(group.items, members).map { $0.json(replacing: $1) }
        group.fields.change("items", to: JSONValue(group.members))
        return group
    }

    /// The same group with its members in another order, given by the places that they have now.
    public func ordered(_ places: [Int]) -> PageGroup {
        var group = self
        group.items = places.map { items[$0] }.numbered
        group.members = places.map { members[$0] }
        group.fields.change("items", to: JSONValue(group.members))
        return group
    }

    public func copy(as id: ItemID) -> PageGroup {
        var group = self
        group.id = id
        group.fields["id"] = .string(id.description)
        return group
    }
}

extension PageItem {
    /// The item as it is written into a file, with what is known about it from `old`.
    fileprivate func json(replacing old: JSONValue) -> JSONValue {
        guard case .ink(let layer) = self, var fields = old.object else { return fields.map(JSONValue.object) ?? old }
        fields["id"] = .string(layer.id.description)
        fields["locked"] = layer.isLocked ? .bool(true) : nil
        fields["strokes"] = JSONValue(layer.strokes.map { .object($0.fields) })
        return .object(fields)
    }

    /// `nil` for ink and for what this version doesn't know.
    public var fields: JSONObject? {
        switch self {
        case .shape(let shape): shape.fields
        case .connector(let connector): connector.fields
        case .group(let group): group.fields
        case .ink, .other: nil
        }
    }

    public var shape: PageShape? {
        if case .shape(let shape) = self { shape } else { nil }
    }

    public var connector: PageConnector? {
        if case .connector(let connector) = self { connector } else { nil }
    }

    /// The item, and everything in it if it is a group.
    public var nested: [PageItem] {
        if case .group(let group) = self { [self] + group.items.flatMap(\.nested) } else { [self] }
    }
}

extension InkLayer {
    public func locked(_ isLocked: Bool) -> InkLayer {
        var layer = self
        layer.isLocked = isLocked
        return layer
    }

    /// The same layer under another id and with other strokes.
    public func copy(as id: ItemID, strokes: [Stroke]) -> InkLayer {
        var layer = self
        layer.id = id
        layer.strokes = strokes
        return layer
    }
}
