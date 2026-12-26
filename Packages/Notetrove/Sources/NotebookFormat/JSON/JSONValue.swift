public enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    /// An array that contains only integers. Strokes consist of such arrays, and this takes a fraction of the memory.
    case integers([Int])
    /// Any other array. Use `init(_:)`, which chooses between the two. Equal arrays would otherwise compare unequal.
    case mixedArray([JSONValue])
    case object(JSONObject)

    /// Compares texts by their code points. Swift considers "é" and "e" with an accent equal, and the format doesn't.
    public static func == (left: JSONValue, right: JSONValue) -> Bool {
        switch (left, right) {
        case (.null, .null): true
        case (.bool(let left), .bool(let right)): left == right
        case (.number(let left), .number(let right)): left == right
        case (.string(let left), .string(let right)): ExactText(left) == ExactText(right)
        case (.integers(let left), .integers(let right)): left == right
        case (.mixedArray(let left), .mixedArray(let right)): left == right
        case (.object(let left), .object(let right)): left == right
        default: false
        }
    }

    /// The integers that `integers` can hold, and that a `Double` represents exactly.
    static let integerRange = -(1 << 53)...(1 << 53)

    /// Stores the array as `integers` if possible, so that equal arrays are always represented the same way.
    public init(_ values: [JSONValue]) {
        let integers = values.compactMap(\.integer)
        self = integers.count == values.count && !values.isEmpty ? .integers(integers) : .mixedArray(values)
    }

    public init(_ value: Int) {
        self = .number(Double(value))
    }

    public var integer: Int? {
        guard case .number(let number) = self, let integer = Int(exactly: number) else { return nil }
        return Self.integerRange.contains(integer) ? integer : nil
    }

    public var number: Double? {
        guard case .number(let number) = self else { return nil }
        return number
    }

    public var string: String? {
        guard case .string(let string) = self else { return nil }
        return string
    }

    public var object: JSONObject? {
        guard case .object(let object) = self else { return nil }
        return object
    }

    public var elements: [JSONValue]? {
        switch self {
        case .mixedArray(let values): values
        case .integers(let integers): integers.map { JSONValue($0) }
        default: nil
        }
    }
}
