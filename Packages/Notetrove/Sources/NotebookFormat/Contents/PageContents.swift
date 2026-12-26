/// What can be shown of a page, and what is damaged.
///
/// Damaged parts are left out here and stay in the page. A page with damage must not be edited, because its file
/// would be written again without anyone having seen everything in it.
public struct PageContents: Hashable, Sendable {
    public let width: Double
    public let height: Double
    public let background: Background
    public let items: [PageItem]
    public let damage: [DamageError]
}

public indirect enum PageItem: Hashable, Sendable {
    case ink(InkLayer)
    case group([PageItem])
    /// An item that this version of the app can't draw. The place of its frame is marked on the page, if it has one.
    case other(frame: PageRect?)
}

/// Strokes from bottom to top.
public struct InkLayer: Hashable, Sendable {
    /// The position among the items of the page or group.
    public let index: Int
    /// Whether new highlighter strokes go here instead of notes.
    public let isForHighlights: Bool
    /// Whether the layer is multiplied with what lies beneath it.
    public let isMultiplied: Bool
    /// Whether editors must leave the layer as it is.
    public let isLocked: Bool
    public let strokes: [Stroke]
}

extension PageContents {
    /// The same page with other strokes in one of its layers, without reading all of it again.
    public func replacingStrokes(of layer: InkLayer, with strokes: [Stroke]) -> PageContents {
        let new = InkLayer(
            index: layer.index,
            isForHighlights: layer.isForHighlights,
            isMultiplied: layer.isMultiplied,
            isLocked: layer.isLocked,
            strokes: strokes
        )
        return PageContents(
            width: width,
            height: height,
            background: background,
            items: items.map { item in
                if case .ink(let old) = item, old.index == layer.index { .ink(new) } else { item }
            },
            damage: damage
        )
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

    private var damage: [DamageError] = []
    private var itemIDs: Set<String> = []
    private var strokeIDs: Set<StrokeID> = []

    mutating func read(_ page: Page) -> PageContents {
        if !page.hasValidErasedStrokes {
            damage.append(DamageError(place: "page", field: "erased"))
        }
        let background = attempt { () throws(DamageError) in
            try page.fields["background"].map { json throws(DamageError) in try Background(json) }
        }
        let items = readItems(page.items, depth: 0)
        return PageContents(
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

    private mutating func readItems(_ items: [JSONValue], depth: Int) -> [PageItem] {
        items.enumerated().compactMap { index, json in
            guard let item = json.object, let id = item["id"]?.string, PageID(id) != nil,
                let type = item["type"]?.string,
                itemIDs.insert(id).inserted
            else {
                damage.append(DamageError(place: "item", field: "id"))
                return nil
            }
            switch type {
            case "ink": return readLayer(item, index: index, place: "ink \(id)")
            case "group": return readGroup(item, depth: depth, place: "group \(id)")
            default:
                if let field = item.damagedField(type: type) {
                    damage.append(DamageError(place: "\(type) \(id)", field: field))
                    return nil
                }
                return .other(frame: PageRect(item["frame"]))
            }
        }
    }

    private mutating func readLayer(_ item: JSONObject, index: Int, place: String) -> PageItem? {
        guard let entries = item["strokes"]?.elements else {
            damage.append(DamageError(place: place, field: "strokes"))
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
                index: index,
                isForHighlights: item["role"] == .string("highlight"),
                isMultiplied: item["blend"] == .string("multiply"),
                isLocked: item["locked"] == .bool(true),
                strokes: strokes
            )
        )
    }

    private mutating func readGroup(_ item: JSONObject, depth: Int, place: String) -> PageItem? {
        guard depth < Self.deepestGroup, let members = item["items"]?.elements else {
            damage.append(DamageError(place: place, field: "items"))
            return nil
        }
        return .group(readItems(members, depth: depth + 1))
    }
}

extension JSONObject {
    /// The first required field of an item that is missing or wrong.
    fileprivate func damagedField(type: String) -> String? {
        let checks: [(field: String, isValid: Bool)] =
            switch type {
            case "text": [("frame", hasFrame), ("paragraphs", self["paragraphs"]?.elements != nil)]
            case "image": [("frame", hasFrame), ("asset", self["asset"]?.string.flatMap(AssetName.init) != nil)]
            case "shape": [("frame", hasFrame), ("kind", self["kind"]?.string != nil)]
            case "connector":
                [
                    ("path", self["path"]?.string.flatMap(PathData.init) != nil),
                    ("stroke", self["stroke"]?.object != nil),
                    ("from", hasEnd("from")), ("to", hasEnd("to")),
                ]
            default: []
            }
        return checks.first { !$0.isValid }?.field
    }

    /// Whether an end of a connector is attached to an item or has a position of its own.
    private func hasEnd(_ field: String) -> Bool {
        guard let end = self[field]?.object else { return false }
        return end["item"]?.string.flatMap(PageID.init) != nil
            ? end["at"]?.coordinates(count: 2) != nil : end["point"]?.coordinates(count: 2) != nil
    }

    private var hasFrame: Bool {
        PageRect(self["frame"]) != nil
    }
}
