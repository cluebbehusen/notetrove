extension JSONValue {
    /// The form defined by RFC 8785, from which hashes are computed.
    public var canonicalText: String {
        var text = ""
        appendCanonicalText(to: &text)
        return text
    }

    /// Whether the canonical text comes later in the order of its code points.
    func isGreater(than other: JSONValue) -> Bool {
        other.canonicalText.utf8.lexicographicallyPrecedes(canonicalText.utf8)
    }

    private func appendCanonicalText(to text: inout String) {
        switch self {
        case .number(let number):
            text += number.canonicalText
        case .mixedArray(let values):
            text.appendList(values, "[", "]") { $1.appendCanonicalText(to: &$0) }
        case .object(let object):
            let entries = object.entries.sorted { $0.key.utf16.lexicographicallyPrecedes($1.key.utf16) }
            text.appendList(entries, "{", "}") { text, entry in
                text.appendQuoted(entry.key)
                text += ":"
                entry.value.appendCanonicalText(to: &text)
            }
        case .null, .bool, .string, .integers:
            appendCompactText(to: &text)
        }
    }

    /// The form used in files: keys keep their order, and numbers have no exponent.
    func appendCompactText(to text: inout String) {
        switch self {
        case .null: text += "null"
        case .bool(let value): text += value ? "true" : "false"
        case .number(let number): text += number.decimalText
        case .string(let string): text.appendQuoted(string)
        case .integers(let integers): text.appendList(integers, "[", "]") { $0 += String($1) }
        case .mixedArray(let values): text.appendList(values, "[", "]") { $1.appendCompactText(to: &$0) }
        case .object(let object):
            text.appendList(object.entries, "{", "}") { text, entry in
                text.appendQuoted(entry.key)
                text += ":"
                entry.value.appendCompactText(to: &text)
            }
        }
    }
}

extension String {
    mutating func appendList<Element>(
        _ elements: [Element],
        _ opening: String,
        _ closing: String,
        append: (inout String, Element) -> Void
    ) {
        self += opening
        for (index, element) in elements.enumerated() {
            if index > 0 { self += "," }
            append(&self, element)
        }
        self += closing
    }

    mutating func appendQuoted(_ string: String) {
        self += "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": self += "\\\""
            case "\\": self += "\\\\"
            case "\u{8}": self += "\\b"
            case "\u{c}": self += "\\f"
            case "\n": self += "\\n"
            case "\r": self += "\\r"
            case "\t": self += "\\t"
            case "\0"..<" ":
                let digits = String(scalar.value, radix: 16)
                self += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
            default: unicodeScalars.append(scalar)
            }
        }
        self += "\""
    }
}

extension Double {
    /// The shortest digits that read back as this number, and the position of the decimal point among them.
    private var shortestDigits: (digits: String, point: Int) {
        let parts = magnitude.description.split(separator: "e")
        let exponent = parts.dropFirst().first.flatMap { Int($0) } ?? 0
        let integerDigits = parts[0].prefix { $0 != "." }.count
        let digits = parts[0].filter { $0 != "." }
        let significant = digits.drop { $0 == "0" }
        let trailingZeros = significant.reversed().prefix { $0 == "0" }.count
        let point = integerDigits + exponent - (digits.count - significant.count)
        return (String(significant.dropLast(trailingZeros)), point)
    }

    var decimalText: String {
        guard self != 0 else { return "0" }
        let (digits, point) = shortestDigits
        let sign = self < 0 ? "-" : ""
        if point <= 0 {
            return sign + "0." + String(repeating: "0", count: -point) + digits
        }
        if point >= digits.count {
            return sign + digits + String(repeating: "0", count: point - digits.count)
        }
        return sign + digits.prefix(point) + "." + digits.dropFirst(point)
    }

    fileprivate var canonicalText: String {
        guard self != 0, magnitude < 1e-6 || magnitude >= 1e21 else { return decimalText }
        let (digits, point) = shortestDigits
        let fraction = digits.dropFirst()
        let exponent = point - 1
        return (self < 0 ? "-" : "") + digits.prefix(1) + (fraction.isEmpty ? "" : "." + fraction)
            + (exponent < 0 ? "e" : "e+") + String(exponent)
    }
}
