/// One page of a notebook.
///
/// A page keeps all fields of its file, including those this version of the app doesn't know, so that they survive
/// being saved.
public struct Page: Hashable, Sendable {
    static let kind = "notetrove-page"
    private static let largestSide = 20_000.0

    public let id: PageID
    public private(set) var fields: JSONObject

    public var clock: VersionVector {
        didSet { fields["clock"] = clock.json }
    }

    /// The contents from bottom to top.
    public var items: [JSONValue] {
        didSet { fields["items"] = JSONValue(items) }
    }

    /// Whether the page has no edges. Its items can be anywhere, also at negative coordinates.
    public let isCanvas: Bool
    /// 0 for a canvas.
    public private(set) var width: Double
    public private(set) var height: Double

    public init(id: PageID, width: Double, height: Double, background: Background? = nil, items: [JSONValue]) {
        self.id = id
        self.items = items
        self.width = width
        self.height = height
        isCanvas = false
        clock = VersionVector()
        fields = Self.header(id, clock)
        fields["size"] = JSONValue([.number(width), .number(height)])
        fields["background"] = background?.json
        fields["items"] = JSONValue(items)
    }

    public init(canvas id: PageID, items: [JSONValue]) {
        self.id = id
        self.items = items
        (width, height) = (0, 0)
        isCanvas = true
        clock = VersionVector()
        fields = Self.header(id, clock)
        fields["canvas"] = .bool(true)
        fields["items"] = JSONValue(items)
    }

    private static func header(_ id: PageID, _ clock: VersionVector) -> JSONObject {
        [
            "format": .string(kind), "version": .string(DocumentHeader.version), "id": .string(id.description),
            "clock": clock.json,
        ]
    }

    init(_ json: JSONValue) throws(DocumentError) {
        (fields, clock) = try DocumentHeader.check(json, kind: Self.kind)
        guard let id = fields["id"]?.string.flatMap(PageID.init) else { throw .invalidField("id") }
        guard let items = fields["items"]?.elements else { throw .invalidField("items") }
        self.id = id
        self.items = items
        isCanvas = fields["canvas"] == .bool(true)
        guard !isCanvas else {
            (width, height) = (0, 0)
            return
        }
        guard let size = fields["size"]?.coordinates(count: 2), size.allSatisfy({ $0 > 0 && $0 <= Self.largestSide })
        else { throw .invalidField("size") }
        width = size[0]
        height = size[1]
    }

    /// Puts other strokes into an ink layer. `removed` are the ones that were there before and are gone now.
    ///
    /// Merging needs to know them, or they would come back from another device.
    public mutating func replaceStrokes(inLayer index: Int, with strokes: [Stroke], removed: Set<StrokeID>) {
        guard items.indices.contains(index), var layer = items[index].object else { return }
        layer["strokes"] = JSONValue(strokes.map { .object($0.fields) })
        items[index] = .object(layer)
        let erased = erasedStrokes.union(removed)
        if !erased.isEmpty {
            erasedStrokes = erased.subtracting(strokeIDs)
        }
    }

    public mutating func setSize(width: Double, height: Double) {
        self.width = width
        self.height = height
        fields["size"] = JSONValue([.number(width), .number(height)])
    }

    /// The page this one conflicts with, if it was kept because two devices had changed the same page.
    public var conflictOf: PageID? {
        fields["conflictOf"]?.string.flatMap(PageID.init)
    }

    /// The version of the merge rules that last settled a conflict in this page, or 0.
    var mergeRules: Int {
        get { fields["merged"]?.integer ?? 0 }
        set { fields["merged"] = newValue == 0 ? nil : JSONValue(newValue) }
    }

    /// Whether `erased` is a list of stroke ids, or missing.
    var hasValidErasedStrokes: Bool {
        guard let erased = fields["erased"] else { return true }
        return erased.elements?.allSatisfy { $0.string.flatMap(StrokeID.init) != nil } ?? false
    }

    /// Strokes that were on the page once. Merging needs them to tell erased strokes from new ones.
    public var erasedStrokes: Set<StrokeID> {
        get { Set((fields["erased"]?.elements ?? []).compactMap { $0.string.flatMap(StrokeID.init) }) }
        set {
            let sorted = newValue.sorted().map { JSONValue.string($0.description) }
            fields["erased"] = sorted.isEmpty ? nil : JSONValue(sorted)
        }
    }

    /// The strokes in the ink layers of the page, with an id twice if two layers have it.
    public var strokeIDs: [StrokeID] {
        let layers = items.compactMap(\.object).filter { $0["type"] == .string("ink") }
        let strokes = layers.flatMap { $0["strokes"]?.elements ?? [] }
        return strokes.compactMap { $0.object?["id"]?.string.flatMap(StrokeID.init) }
    }

    /// The items of the page, without those in groups.
    public var itemIDs: [ItemID] {
        items.compactMap { $0.object?["id"]?.string.flatMap(ItemID.init) }
    }

    /// The same contents as a page of its own, next to the page it conflicts with.
    func copy(as id: PageID, clock: VersionVector) -> Page {
        Page(original: self, id: id, clock: clock)
    }

    private init(original: Page, id: PageID, clock: VersionVector) {
        self.id = id
        self.clock = clock
        items = original.items
        isCanvas = original.isCanvas
        width = original.width
        height = original.height
        fields = original.fields
        fields["id"] = .string(id.description)
        fields["clock"] = clock.json
        fields["conflictOf"] = .string(original.id.description)
    }
}
