import NotebookFormat

/// What a file in a notebook is, judged by its name. See sections 2 and 10 of the specification.
enum FileName: Hashable {
    case pageList
    /// Another version of the page list, such as `notebook 2.json`.
    case otherPageList
    case page(PageID, isCompressed: Bool)
    /// A file that a sync service made from a page, such as `<page id> (conflicted copy).json.gz`.
    case otherPage
    /// A temporary file of an interrupted save. It can be the only copy of a version.
    case leftoverPageList
    case leftoverPage
    case asset(AssetName)
    /// Not ours. It is neither read nor removed.
    case unknown

    init(_ name: String) {
        if name == "notebook.json" {
            self = .pageList
        } else if name.hasPrefix("notebook"), name.hasSuffix(".json") {
            self = .otherPageList
        } else if name.hasPrefix(".notebook"), Self.isTemporary(name) {
            self = .leftoverPageList
        } else if name.hasPrefix("pages/") {
            self = Self.page(String(name.dropFirst("pages/".count)))
        } else if name.hasPrefix("assets/"), let asset = AssetName(String(name.dropFirst("assets/".count))) {
            self = .asset(asset)
        } else {
            self = .unknown
        }
    }

    static func path(of page: PageID, isCompressed: Bool) -> String {
        "pages/\(page).json" + (isCompressed ? ".gz" : "")
    }

    private static func page(_ name: String) -> FileName {
        if name.hasPrefix(".") {
            return isTemporary(name) ? .leftoverPage : .unknown
        }
        for (suffix, isCompressed) in [(".json.gz", true), (".json", false)] where name.hasSuffix(suffix) {
            return PageID(String(name.dropLast(suffix.count))).map { .page($0, isCompressed: isCompressed) }
                ?? .otherPage
        }
        return .unknown
    }

    /// Whether the name is one that a temporary file for a document gets: `.<file name>.<8 hexadecimal digits>.tmp`.
    private static func isTemporary(_ name: String) -> Bool {
        let parts = name.split(separator: ".")
        guard parts.last == "tmp", let digits = parts.dropLast().last, StrokeID(String(digits)) != nil else {
            return false
        }
        let original = parts.dropLast(2)
        return original.last == "json" || original.suffix(2) == ["json", "gz"]
    }
}
