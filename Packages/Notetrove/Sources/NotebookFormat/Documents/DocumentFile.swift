/// Turns the contents of files into documents and back.
public enum DocumentFile {
    static let largestSize = 64 << 20

    public static func readPage(_ bytes: [UInt8]) throws(DocumentError) -> Page {
        try Page(parse(bytes))
    }

    public static func readPageList(_ bytes: [UInt8]) throws(DocumentError) -> PageList {
        try PageList(parse(bytes))
    }

    public static func write(_ page: Page, compressed: Bool = true) -> [UInt8] {
        let text = [UInt8](page.fields.documentText.utf8)
        return compressed ? Gzip.compress(text) : text
    }

    /// Page lists are never compressed.
    public static func write(_ pageList: PageList) -> [UInt8] {
        [UInt8](pageList.fields.documentText.utf8)
    }

    private static func parse(_ bytes: [UInt8]) throws(DocumentError) -> JSONValue {
        guard !bytes.isEmpty else { throw .empty }
        guard bytes.count <= largestSize else { throw .tooLarge }
        let text = Gzip.isCompressed(bytes) ? try Gzip.decompress(bytes, limit: largestSize) : bytes
        do {
            return try JSONParser.parse(text)
        } catch {
            throw .invalidJSON(error)
        }
    }
}

extension JSONObject {
    /// The layout of section 3 of the specification. Pages, items, and strokes each start a line, so that tools that
    /// compare lines show small differences.
    var documentText: String {
        var text = "{\n"
        for (index, entry) in entries.enumerated() {
            if index > 0 { text += ",\n" }
            text += " "
            text.appendQuoted(entry.key)
            text += ":"
            switch (entry.key, entry.value.elements) {
            case ("items", let items?): text.appendLines(items, indent: 2) { $1.appendItemText(to: &$0, indent: 2) }
            case ("pages", let lines?), ("bookmarks", let lines?):
                text.appendLines(lines, indent: 2) { $1.appendCompactText(to: &$0) }
            default: entry.value.appendCompactText(to: &text)
            }
        }
        return text + "\n}\n"
    }
}

extension JSONValue {
    fileprivate func appendItemText(to text: inout String, indent: Int) {
        guard let item = object else {
            appendCompactText(to: &text)
            return
        }
        text.appendList(item.entries, "{", "}") { text, entry in
            text.appendQuoted(entry.key)
            text += ":"
            switch (item["type"], entry.key, entry.value.elements) {
            case (.string("ink"), "strokes", let strokes?):
                text.appendLines(strokes, indent: indent + 1) { $1.appendCompactText(to: &$0) }
            case (.string("group"), "items", let items?):
                text.appendLines(items, indent: indent + 1) { $1.appendItemText(to: &$0, indent: indent + 1) }
            default: entry.value.appendCompactText(to: &text)
            }
        }
    }
}

extension String {
    fileprivate mutating func appendLines(
        _ values: [JSONValue],
        indent: Int,
        append: (inout String, JSONValue) -> Void
    ) {
        guard !values.isEmpty else {
            self += "[]"
            return
        }
        self += "[\n"
        for (index, value) in values.enumerated() {
            if index > 0 { self += ",\n" }
            self += String(repeating: " ", count: indent)
            append(&self, value)
        }
        self += "\n" + String(repeating: " ", count: indent - 1) + "]"
    }
}
