/// A strict parser for the JSON that the notebook format allows.
///
/// `JSONDecoder` accepts an object with the same key twice and doesn't report the order of keys. `JSONSerialization`
/// also returns some decimals slightly changed, which would give a page a different hash on another device.
struct JSONParser {
    static let deepestNesting = 64

    private let bytes: [UInt8]
    private var position = 0
    private var depth = 0

    static func parse(_ bytes: [UInt8]) throws(JSONError) -> JSONValue {
        var parser = JSONParser(bytes: bytes)
        let value = try parser.parseValue()
        parser.skipWhitespace()
        guard parser.position == bytes.count else { throw parser.error(.unexpectedCharacter) }
        return value
    }

    private init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    private var current: UInt8? {
        position < bytes.count ? bytes[position] : nil
    }

    private func error(_ reason: JSONError.Reason) -> JSONError {
        JSONError(reason: position < bytes.count ? reason : .unexpectedEnd, offset: position)
    }

    private mutating func skipWhitespace() {
        while let byte = current, byte == .space || byte == .newline || byte == .tab || byte == .carriageReturn {
            position += 1
        }
    }

    private mutating func skip(_ byte: UInt8) -> Bool {
        guard current == byte else { return false }
        position += 1
        return true
    }

    private mutating func expect(_ byte: UInt8) throws(JSONError) {
        guard skip(byte) else { throw error(.unexpectedCharacter) }
    }

    private mutating func parseValue() throws(JSONError) -> JSONValue {
        skipWhitespace()
        switch current {
        case UInt8(ascii: "{"): return try nested { parser throws(JSONError) in try parser.parseObject() }
        case UInt8(ascii: "["): return try nested { parser throws(JSONError) in try parser.parseArray() }
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): return try parseWord("true", .bool(true))
        case UInt8(ascii: "f"): return try parseWord("false", .bool(false))
        case UInt8(ascii: "n"): return try parseWord("null", .null)
        default: return .number(try parseNumber())
        }
    }

    private mutating func nested(
        _ parse: (inout JSONParser) throws(JSONError) -> JSONValue
    ) throws(JSONError) -> JSONValue {
        guard depth < Self.deepestNesting else { throw error(.nestedTooDeeply) }
        depth += 1
        position += 1
        let value = try parse(&self)
        depth -= 1
        return value
    }

    private mutating func parseWord(_ word: StaticString, _ value: JSONValue) throws(JSONError) -> JSONValue {
        for index in 0..<word.utf8CodeUnitCount {
            try expect(word.utf8Start[index])
        }
        return value
    }

    private mutating func parseObject() throws(JSONError) -> JSONValue {
        var object = JSONObject()
        skipWhitespace()
        if skip(UInt8(ascii: "}")) { return .object(object) }
        repeat {
            skipWhitespace()
            let start = position
            let key = try parseString()
            guard object[key] == nil else { throw JSONError(reason: .duplicateKey, offset: start) }
            skipWhitespace()
            try expect(UInt8(ascii: ":"))
            object[key] = try parseValue()
            skipWhitespace()
        } while skip(UInt8(ascii: ","))
        try expect(UInt8(ascii: "}"))
        return .object(object)
    }

    private mutating func parseArray() throws(JSONError) -> JSONValue {
        skipWhitespace()
        if skip(UInt8(ascii: "]")) { return .mixedArray([]) }
        var integers: [Int] = []
        var values: [JSONValue]?
        repeat {
            let value = try parseValue()
            if values == nil, let integer = value.integer {
                integers.append(integer)
            } else {
                values = (values ?? integers.map { JSONValue($0) }) + [value]
            }
            skipWhitespace()
        } while skip(UInt8(ascii: ","))
        try expect(UInt8(ascii: "]"))
        return values.map(JSONValue.mixedArray) ?? .integers(integers)
    }
}

extension JSONParser {
    private mutating func skipDigits() throws(JSONError) {
        guard let first = current, first.isDigit else { throw error(.invalidNumber) }
        while let byte = current, byte.isDigit {
            position += 1
        }
    }

    private mutating func parseNumber() throws(JSONError) -> Double {
        let start = position
        _ = skip(UInt8(ascii: "-"))
        guard let first = current, first.isDigit else { throw error(.unexpectedCharacter) }
        if !skip(UInt8(ascii: "0")) {
            try skipDigits()
        }
        let endOfInteger = position
        if skip(UInt8(ascii: ".")) {
            try skipDigits()
        }
        if skip(UInt8(ascii: "e")) || skip(UInt8(ascii: "E")) {
            _ = skip(UInt8(ascii: "+")) || skip(UInt8(ascii: "-"))
            try skipDigits()
        }
        if position == endOfInteger, let integer = smallInteger(in: start..<position) {
            return Double(integer)
        }
        let text = String(decoding: bytes[start..<position], as: UTF8.self)
        guard let number = Double(text), number.isFinite else {
            throw JSONError(reason: .invalidNumber, offset: start)
        }
        return number
    }

    /// Avoids a string for each of the many small integers in a page. Longer ones are left to `Double`.
    private func smallInteger(in range: Range<Int>) -> Int? {
        guard range.count <= 16 else { return nil }
        let isNegative = bytes[range.lowerBound] == UInt8(ascii: "-")
        let digits = bytes[(range.lowerBound + (isNegative ? 1 : 0))..<range.upperBound]
        let magnitude = digits.reduce(0) { $0 * 10 + Int($1 - UInt8(ascii: "0")) }
        return isNegative ? -magnitude : magnitude
    }
}

extension JSONParser {
    private mutating func parseString() throws(JSONError) -> String {
        try expect(UInt8(ascii: "\""))
        var text: [UInt8] = []
        let start = position
        while let byte = current, byte != UInt8(ascii: "\"") {
            guard byte >= .space else { throw error(.unexpectedCharacter) }
            position += 1
            if byte == UInt8(ascii: "\\") {
                text.append(contentsOf: Character(try parseEscape()).utf8)
            } else {
                text.append(byte)
            }
        }
        try expect(UInt8(ascii: "\""))
        guard let string = String(validating: text, as: UTF8.self) else {
            throw JSONError(reason: .invalidText, offset: start)
        }
        return string
    }

    private mutating func parseEscape() throws(JSONError) -> Unicode.Scalar {
        guard let byte = current else { throw error(.unexpectedEnd) }
        position += 1
        switch byte {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): return Unicode.Scalar(byte)
        case UInt8(ascii: "b"): return "\u{8}"
        case UInt8(ascii: "f"): return "\u{c}"
        case UInt8(ascii: "n"): return "\n"
        case UInt8(ascii: "r"): return "\r"
        case UInt8(ascii: "t"): return "\t"
        case UInt8(ascii: "u"): return try parseUnicodeEscape()
        default: throw JSONError(reason: .unexpectedCharacter, offset: position - 1)
        }
    }

    private mutating func parseUnicodeEscape() throws(JSONError) -> Unicode.Scalar {
        let start = position
        let first = try parseCodeUnit()
        if let scalar = Unicode.Scalar(first) { return scalar }
        guard UTF16.isLeadSurrogate(first), skip(UInt8(ascii: "\\")), skip(UInt8(ascii: "u")) else {
            throw JSONError(reason: .invalidText, offset: start)
        }
        let second = try parseCodeUnit()
        guard UTF16.isTrailSurrogate(second) else { throw JSONError(reason: .invalidText, offset: start) }
        return UTF16.decode(UTF16.EncodedScalar([first, second]))
    }

    private mutating func parseCodeUnit() throws(JSONError) -> UInt16 {
        var unit: UInt16 = 0
        for _ in 0..<4 {
            guard let digit = current?.hexadecimalValue else { throw error(.unexpectedCharacter) }
            unit = unit << 4 | UInt16(digit)
            position += 1
        }
        return unit
    }
}

extension UInt8 {
    fileprivate static let tab = UInt8(ascii: "\t")
    fileprivate static let newline = UInt8(ascii: "\n")
    fileprivate static let carriageReturn = UInt8(ascii: "\r")
    fileprivate static let space = UInt8(ascii: " ")

    fileprivate var isDigit: Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(self)
    }

    fileprivate var hexadecimalValue: UInt8? {
        switch self {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): self - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): self - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): self - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}
