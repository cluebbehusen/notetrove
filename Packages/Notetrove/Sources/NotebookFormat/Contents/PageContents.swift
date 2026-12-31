/// What can be shown of a page, and what is damaged.
///
/// Damaged parts are left out here and stay in the page. A page with damage must not be edited, because its file
/// would be written again without anyone having seen everything in it.
public struct PageContents: Hashable, Sendable {
    /// Whether the page has no edges. Its width and height are 0 then.
    public let isCanvas: Bool
    public let width: Double
    public let height: Double
    public let background: Background
    public let items: [PageItem]
    public let damage: [DamageError]
}

public enum PageItem: Hashable, Sendable {
    case ink(InkLayer)
    case shape(PageShape)
    case connector(PageConnector)
    case group(PageGroup)
    /// An item that this version of the app can't draw. The place of its frame is marked on the page, if it has one.
    case other(ItemID, frame: PageRect?)

    public var id: ItemID {
        switch self {
        case .ink(let layer): layer.id
        case .shape(let shape): shape.id
        case .connector(let connector): connector.id
        case .group(let group): group.id
        case .other(let id, _): id
        }
    }
}

/// Strokes from bottom to top.
public struct InkLayer: Hashable, Sendable {
    public internal(set) var id: ItemID
    /// The position among the items of the page or group.
    public fileprivate(set) var index: Int
    /// Whether new highlighter strokes go here instead of notes.
    public let isForHighlights: Bool
    /// Whether the layer is multiplied with what lies beneath it.
    public let isMultiplied: Bool
    /// Whether editors must leave the layer as it is.
    public internal(set) var isLocked: Bool
    public internal(set) var strokes: [Stroke]
}

extension PageContents {
    /// The same page with other strokes in one of its layers, without reading all of it again.
    public func replacingStrokes(of layer: InkLayer, with strokes: [Stroke]) -> PageContents {
        PageContents(
            isCanvas: isCanvas,
            width: width,
            height: height,
            background: background,
            items: items.map { item in
                guard case .ink(var new) = item, new.index == layer.index else { return item }
                new.strokes = strokes
                return .ink(new)
            },
            damage: damage
        )
    }
}

extension PageContents {
    /// The typed text in shapes and on connectors, for people who can't see it.
    public var labels: [String] {
        Self.labels(in: items)
    }

    private static func labels(in items: [PageItem]) -> [String] {
        items.flatMap { item -> [String] in
            switch item {
            case .shape(let shape): [shape.label?.plainText].compactMap(\.self)
            case .connector(let connector): [connector.label?.plainText].compactMap(\.self)
            case .group(let group): labels(in: group.items)
            case .ink, .other: []
            }
        }
    }

    /// The same page with other items, in the order in which they are in the page.
    public func replacingItems(with items: [PageItem]) -> PageContents {
        PageContents(
            isCanvas: isCanvas,
            width: width,
            height: height,
            background: background,
            items: items.numbered,
            damage: damage
        )
    }
}

extension [PageItem] {
    /// Every layer of ink knows its place.
    var numbered: [PageItem] {
        enumerated().map { index, item in
            guard case .ink(var layer) = item else { return item }
            layer.index = index
            return .ink(layer)
        }
    }
}

extension PageItem {
    /// `nil` if any part of the item is damaged.
    public init?(_ json: JSONValue) {
        var reader = ContentsReader()
        guard let item = reader.readItems([json], depth: 0).first, reader.damage.isEmpty else { return nil }
        self = item
    }
}

extension Page {
    public var contents: PageContents {
        var reader = ContentsReader()
        return reader.read(self)
    }
}

private struct ContentsReader {
    private static let deepestGroup = 16

    private(set) var damage: [DamageError] = []
    private var itemIDs: Set<ItemID> = []
    private var strokeIDs: Set<StrokeID> = []

    mutating func read(_ page: Page) -> PageContents {
        if !page.hasValidErasedStrokes {
            damage.append(DamageError(place: "page", field: "erased"))
        }
        let background = attempt { () throws(DamageError) in
            try page.fields["background"].map { json throws(DamageError) in
                guard page.isCanvas, let color = json.object?["color"] else {
                    return page.isCanvas ? Background() : try Background(json)
                }
                return try Background(.object(["color": color]))
            }
        }
        let items = readItems(page.items, depth: 0)
        return PageContents(
            isCanvas: page.isCanvas,
            width: page.width,
            height: page.height,
            background: background.flatMap(\.self) ?? Background(),
            items: items,
            damage: damage
        )
    }

    private mutating func attempt<Value>(_ body: () throws(DamageError) -> Value) -> Value? {
        do {
            return try body()
        } catch {
            damage.append(error)
            return nil
        }
    }

    mutating func readItems(_ items: [JSONValue], depth: Int) -> [PageItem] {
        items.enumerated().compactMap { index, json in
            guard let item = json.object, let id = item["id"]?.string.flatMap(ItemID.init),
                let type = item["type"]?.string,
                itemIDs.insert(id).inserted
            else {
                damage.append(DamageError(place: "item", field: "id"))
                return nil
            }
            switch type {
            case "ink": return readLayer(item, id, index: index)
            case "group": return readGroup(item, id, depth: depth)
            case "shape":
                return attempt { () throws(DamageError) in
                    try PageShape(item, id: id).map(PageItem.shape) ?? .other(id, frame: PageRect(item["frame"]))
                }
            case "connector": return attempt { () throws(DamageError) in .connector(try PageConnector(item, id: id)) }
            default:
                if let field = item.damagedField(type: type) {
                    damage.append(DamageError(place: "\(type) \(id)", field: field))
                    return nil
                }
                return .other(id, frame: PageRect(item["frame"]))
            }
        }
    }

    private mutating func readLayer(_ item: JSONObject, _ id: ItemID, index: Int) -> PageItem? {
        guard let entries = item["strokes"]?.elements else {
            damage.append(DamageError(place: "ink \(id)", field: "strokes"))
            return nil
        }
        let strokes = entries.compactMap { json -> Stroke? in
            guard let stroke = attempt({ () throws(DamageError) in try Stroke(json) }) else { return nil }
            guard strokeIDs.insert(stroke.id).inserted else {
                damage.append(DamageError(place: "stroke \(stroke.id)", field: "id"))
                return nil
            }
            return stroke
        }
        return .ink(
            InkLayer(
                id: id,
                index: index,
                isForHighlights: item["role"] == .string("highlight"),
                isMultiplied: item["blend"] == .string("multiply"),
                isLocked: item["locked"] == .bool(true),
                strokes: strokes
            )
        )
    }

    private mutating func readGroup(_ item: JSONObject, _ id: ItemID, depth: Int) -> PageItem? {
        guard depth < Self.deepestGroup, let members = item["items"]?.elements else {
            damage.append(DamageError(place: "group \(id)", field: "items"))
            return nil
        }
        return .group(PageGroup(id: id, fields: item, members: members, items: readItems(members, depth: depth + 1)))
    }
}

extension JSONObject {
    /// The first required field of an item that is missing or wrong.
    fileprivate func damagedField(type: String) -> String? {
        let checks: [(field: String, isValid: Bool)] =
            switch type {
            case "text": [("frame", hasFrame), ("paragraphs", self["paragraphs"]?.elements != nil)]
            case "image": [("frame", hasFrame), ("asset", self["asset"]?.string.flatMap(AssetName.init) != nil)]
            default: []
            }
        return checks.first { !$0.isValid }?.field
    }

    private var hasFrame: Bool {
        PageRect(self["frame"]) != nil
    }
}
