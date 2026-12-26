/// Part of a page that can't be used. The rest of the page is shown, and it can't be edited.
public struct DamageError: Error, Hashable {
    /// The type and id of an item, or the name of a field.
    public let place: String
    public let field: String
}

/// Reads optional fields of an object, and tells missing ones from damaged ones.
struct FieldReader {
    private let object: JSONObject
    private let name: String

    init(_ json: JSONValue, name: String) throws(DamageError) {
        guard let object = json.object else { throw DamageError(place: name, field: "") }
        self.object = object
        self.name = name
    }

    func error(_ field: String) -> DamageError {
        DamageError(place: name, field: field)
    }

    func optional<Value>(
        _ field: String,
        _ read: (JSONValue) throws(DamageError) -> Value
    ) throws(DamageError) -> Value? {
        guard let json = object[field] else { return nil }
        return try read(json)
    }

    func color(_ field: String) throws(DamageError) -> PageColor? {
        try optional(field) { json throws(DamageError) in
            guard let color = json.string.flatMap(PageColor.init) else { throw error(field) }
            return color
        }
    }

    func number(_ field: String, in range: ClosedRange<Double>) throws(DamageError) -> Double? {
        try optional(field) { json throws(DamageError) in
            guard let number = json.number, range.contains(number) else { throw error(field) }
            return number
        }
    }

    func integer(_ field: String, in range: ClosedRange<Int>) throws(DamageError) -> Int? {
        try optional(field) { json throws(DamageError) in
            guard let integer = json.integer, range.contains(integer) else { throw error(field) }
            return integer
        }
    }
}
