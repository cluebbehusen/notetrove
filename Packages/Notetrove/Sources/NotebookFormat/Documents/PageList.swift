/// The contents of `notebook.json`: the order of the pages, and the settings of the notebook.
public struct PageList: Hashable, Sendable {
    /// The mark that stays when a page is deleted.
    public struct Deletion: Hashable, Sendable {
        public let clock: VersionVector
        fileprivate let fields: JSONObject

        /// `time` is in UTC and whole seconds, for example `2026-12-26T12:00:00Z`.
        public init(clock: VersionVector, time: String) {
            self.init(clock: clock, otherFields: ["at": .string(time)])
        }

        fileprivate init?(_ json: JSONValue?) {
            guard let fields = json?.object, let clock = VersionVector(fields["clock"]) else { return nil }
            self.init(clock: clock, otherFields: fields)
        }

        private init(clock: VersionVector, otherFields: JSONObject) {
            var fields = otherFields
            fields["clock"] = clock.json
            self.clock = clock
            self.fields = fields
        }

        public var time: String? {
            fields["at"]?.string
        }

        func joined(with other: Deletion) -> Deletion {
            var joined = fields
            for (key, value) in other.fields.entries {
                joined[key] = joined[key].map { value.isGreater(than: $0) ? value : $0 } ?? value
            }
            return Deletion(clock: clock.merged(with: other.clock), otherFields: joined)
        }
    }

    public struct Bookmark: Hashable, Sendable {
        public let page: PageID
        fileprivate var fields: JSONObject

        public init(page: PageID, title: String) {
            self.page = page
            fields = ["page": .string(page.description), "title": .string(title)]
        }

        fileprivate init?(_ json: JSONValue) {
            guard let fields = json.object, let page = fields["page"]?.string.flatMap(PageID.init) else { return nil }
            self.page = page
            self.fields = fields
        }

        public var title: String {
            get { fields["title"]?.string ?? "" }
            set { fields["title"] = .string(newValue) }
        }
    }

    static let kind = "notetrove"

    public let id: NotebookID
    public private(set) var fields: JSONObject

    public var clock: VersionVector {
        didSet { fields["clock"] = clock.json }
    }

    /// The pages in reading order. A listed page may be missing on this device.
    public var pages: [PageID] {
        didSet { fields["pages"] = JSONValue(pages.map { .string($0.description) }) }
    }

    /// Marks for deleted pages. They are never removed, because an old version of a page can turn up at any time.
    public var deletions: [PageID: Deletion] {
        didSet { fields["deletedPages"] = Self.json(for: deletions) }
    }

    public init(id: NotebookID, pages: [PageID]) {
        self.id = id
        self.pages = pages
        clock = VersionVector()
        deletions = [:]
        fields = [
            "format": .string(Self.kind),
            "version": .string(DocumentHeader.version),
            "id": .string(id.description),
            "clock": clock.json,
            "pages": JSONValue(pages.map { .string($0.description) }),
        ]
    }

    init(original: PageList, id: NotebookID, clock: VersionVector) {
        self.id = id
        self.clock = clock
        pages = original.pages
        deletions = original.deletions
        fields = original.fields
        fields["id"] = .string(id.description)
        fields["clock"] = clock.json
    }

    init(_ json: JSONValue) throws(DocumentError) {
        (fields, clock) = try DocumentHeader.check(json, kind: Self.kind)
        guard let id = fields["id"]?.string.flatMap(NotebookID.init) else { throw .invalidField("id") }
        guard let pages = Self.pages(from: fields["pages"]) else { throw .invalidField("pages") }
        guard let deletions = Self.deletions(from: fields["deletedPages"]) else { throw .invalidField("deletedPages") }
        self.id = id
        self.pages = pages
        self.deletions = deletions
    }

    public var bookmarks: [Bookmark] {
        get { (fields["bookmarks"]?.elements ?? []).compactMap(Bookmark.init) }
        set { fields["bookmarks"] = newValue.isEmpty ? nil : JSONValue(newValue.map { .object($0.fields) }) }
    }

    public var tags: [String] {
        get { (fields["tags"]?.elements ?? []).compactMap(\.string) }
        set { fields["tags"] = newValue.isEmpty ? nil : JSONValue(newValue.map(JSONValue.string)) }
    }

    /// Whether pages stay light when the device has a dark appearance.
    public var isAlwaysLight: Bool {
        get { fields["paper"]?.string == "light" }
        set { fields["paper"] = newValue ? .string("light") : nil }
    }

    /// The name of the cover, `nil` for the first page. It can be one that this version of the app doesn't know.
    public var cover: String? {
        get { fields["cover"]?.string }
        set { fields["cover"] = newValue.map(JSONValue.string) }
    }

    /// Whether page files are compressed. People who keep notebooks in version control can turn it off.
    public var storesPagesCompressed: Bool {
        fields["pageFiles"]?.string != "plain"
    }

    /// The version of the merge rules that last settled a conflict in this list, or 0.
    var mergeRules: Int {
        get { fields["merged"]?.integer ?? 0 }
        set { fields["merged"] = newValue == 0 ? nil : JSONValue(newValue) }
    }
}

extension PageList {
    mutating func addBookmarksAndTags(of other: PageList) {
        for name in ["bookmarks", "tags"] {
            let entries = fields[name]?.elements ?? []
            let added = (other.fields[name]?.elements ?? []).filter { !entries.contains($0) }
            if !added.isEmpty {
                fields[name] = JSONValue(entries + added)
            }
        }
    }

    mutating func removeBookmarksOfUnlistedPages() {
        guard let entries = fields["bookmarks"]?.elements else { return }
        let listed = Set(pages.map(\.description))
        let kept = entries.filter { listed.contains($0.object?["page"]?.string ?? "") }
        if kept.count < entries.count {
            fields["bookmarks"] = JSONValue(kept)
        }
    }
}

extension PageList {
    private static func pages(from json: JSONValue?) -> [PageID]? {
        guard let entries = json?.elements else { return nil }
        let pages = entries.compactMap { $0.string.flatMap(PageID.init) }
        guard pages.count == entries.count, Set(pages).count == pages.count else { return nil }
        return pages
    }

    private static func deletions(from json: JSONValue?) -> [PageID: Deletion]? {
        guard let json else { return [:] }
        guard let object = json.object else { return nil }
        var deletions: [PageID: Deletion] = [:]
        for key in object.keys {
            guard let page = PageID(key), let deletion = Deletion(object[key]) else { return nil }
            deletions[page] = deletion
        }
        return deletions
    }

    private static func json(for deletions: [PageID: Deletion]) -> JSONValue {
        var object = JSONObject()
        for (page, deletion) in deletions.sorted(by: { $0.key < $1.key }) {
            object[page.description] = .object(deletion.fields)
        }
        return .object(object)
    }
}
