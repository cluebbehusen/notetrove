/// A JSON object that remembers the order of its keys. Two objects are equal if they have the same fields in any order.
public struct JSONObject: Sendable {
    private var order: [ExactText]
    private var values: [ExactText: JSONValue]

    public init() {
        order = []
        values = [:]
    }

    public var keys: [String] {
        order.map(\.string)
    }

    /// All fields in order.
    var entries: [(key: String, value: JSONValue)] {
        order.compactMap { key in values[key].map { (key.string, $0) } }
    }

    /// Changing a value keeps its place, and a new key goes to the end. Setting `nil` removes the field.
    public subscript(key: String) -> JSONValue? {
        get { values[ExactText(key)] }
        set {
            let key = ExactText(key)
            let old = values[key]
            values[key] = newValue
            if old == nil, newValue != nil {
                order.append(key)
            } else if old != nil, newValue == nil {
                order.removeAll { $0 == key }
            }
        }
    }

    public func removing(_ removed: Set<String>) -> JSONObject {
        let removed = Set(removed.map(ExactText.init))
        var copy = self
        copy.order.removeAll(where: removed.contains)
        for key in removed {
            copy.values[key] = nil
        }
        return copy
    }
}

extension JSONObject: Hashable {
    public static func == (left: JSONObject, right: JSONObject) -> Bool {
        left.values == right.values
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(values)
    }
}

extension JSONObject: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self.init()
        for (key, value) in elements {
            self[key] = value
        }
    }
}
