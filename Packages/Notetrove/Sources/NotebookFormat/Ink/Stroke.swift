public import Foundation

public enum Ink: String, CaseIterable, Sendable {
    case pen, monoline, fountain, reed, marker, pencil, crayon, watercolor
}

/// The part of a stroke that is visible after some of it was erased.
public struct StrokeMask: Hashable, Sendable {
    public var path: PathData
    public var usesEvenOddRule: Bool

    public init(path: PathData, usesEvenOddRule: Bool = false) {
        self.path = path
        self.usesEvenOddRule = usesEvenOddRule
    }

    init?(_ json: JSONValue) {
        guard let fields = json.object, let path = fields["d"]?.string.flatMap(PathData.init) else { return nil }
        self.init(path: path, usesEvenOddRule: fields["rule"]?.string == "evenodd")
    }

    var json: JSONValue {
        .object(["d": .string(path.text), "rule": .string(usesEvenOddRule ? "evenodd" : "nonzero")])
    }
}

/// A stroke that is complete and in range. Like a page it keeps fields that this version of the app doesn't know.
public struct Stroke: Hashable, Sendable {
    public private(set) var id: StrokeID
    public private(set) var fields: JSONObject
    private let count: Int
    /// The extension for what only PencilKit needs, described in section 12 of the specification.
    static let ownExtension = "com.apple.pencilkit"

    /// The ink to draw with. An unknown ink looks like a pen.
    public let ink: Ink

    public var color: PageColor {
        didSet { change("color", to: .string(color.text)) }
    }

    /// Applied to the finished mark, including its width and mask.
    public var transform: PageTransform {
        didSet { change("transform", to: transform == .identity ? nil : transform.json(replacing: oldValue)) }
    }

    /// In coordinates before the transform.
    public var mask: StrokeMask? {
        didSet { change("mask", to: mask?.json) }
    }

    /// `nil` if a value is out of range, or if there are no points or too many.
    public init?(id: StrokeID, ink: Ink, color: PageColor, points: [StrokePoint]) {
        guard (1...StrokeChannel.mostPoints).contains(points.count) else { return nil }
        var fields: JSONObject = [
            "id": .string(id.description), "ink": .string(ink.rawValue), "color": .string(color.text),
            "n": JSONValue(points.count),
        ]
        let usual = StrokePoint(x: 0, y: 0, width: 0)
        for channel in StrokeChannel.allCases {
            let property = channel.property
            guard let json = channel.json(for: points.map { $0[keyPath: property] }) else { return nil }
            let isUsual =
                switch channel {
                case .x, .y, .width: false
                case .height: json == fields["w"]
                default: json == channel.json(for: [usual[keyPath: property]])
                }
            fields[channel.rawValue] = isUsual ? nil : json
        }
        self.id = id
        self.ink = ink
        self.color = color
        self.fields = fields
        count = points.count
        transform = .identity
        mask = nil
    }

    /// The reason for an error is the name of the damaged field.
    init(_ json: JSONValue) throws(DamageError) {
        guard let fields = json.object, let id = fields["id"]?.string.flatMap(StrokeID.init) else {
            throw DamageError(place: "stroke", field: "id")
        }
        func required<Value>(_ field: String, _ value: Value?) throws(DamageError) -> Value {
            guard let value else { throw DamageError(place: "stroke \(id)", field: field) }
            return value
        }
        self.id = id
        self.fields = fields
        count = try required("n", fields["n"]?.integer)
        let name = try required("ink", fields["ink"]?.string)
        ink = Ink(rawValue: name) ?? .pen
        color = try required("color", fields["color"]?.string.flatMap(PageColor.init))
        transform =
            try fields["transform"].map { json throws(DamageError) in
                try required("transform", PageTransform(json))
            } ?? .identity
        mask = try fields["mask"].map { json throws(DamageError) in try required("mask", StrokeMask(json)) }
        for channel in StrokeChannel.allCases where channel.isRequired || fields[channel.rawValue] != nil {
            _ = try required(channel.rawValue, channel.steps(of: fields))
        }
    }

    /// The same stroke under another id, for example on another page.
    public func copy(as id: StrokeID) -> Stroke {
        var copy = self
        copy.id = id
        copy.fields["id"] = .string(id.description)
        return copy
    }

    public var points: [StrokePoint] {
        var points = Array(repeating: StrokePoint(x: 0, y: 0, width: 0), count: count)
        if let duration, count > 1 {
            for index in points.indices {
                points[index].time = Double(duration) / 1000 * Double(index) / Double(count - 1)
            }
        }
        for channel in StrokeChannel.allCases {
            guard let steps = channel.steps(of: fields) else { continue }
            let property = channel.property
            for (index, value) in steps.enumerated() {
                points[index][keyPath: property] = Double(value) / Double(channel.scale)
            }
        }
        return points
    }

    /// Also removes extensions of other software, since they may no longer fit the stroke.
    private mutating func change(_ field: String, to value: JSONValue?) {
        fields[field] = value
        guard let extensions = fields["ext"]?.object else { return }
        let ours = extensions[Self.ownExtension]
        fields["ext"] = ours.map { .object([Self.ownExtension: $0]) }
    }

    /// What only PencilKit needs, described in section 12 of the specification.
    public var pencilKitExtension: JSONObject? {
        fields["ext"]?.object?[Self.ownExtension]?.object
    }

    public mutating func setPencilKitExtension(_ extension: JSONObject, renderState: JSONValue?) {
        var own = `extension`
        own["renderState"] = renderState
        fields["ext"] = own.keys.isEmpty ? nil : .object([Self.ownExtension: .object(own)])
    }

    /// When the stroke began, in milliseconds since 1970.
    public var start: Int? {
        get { fields["start"]?.integer }
        set { fields["start"] = newValue.map { JSONValue($0) } }
    }

    /// How long it took, in milliseconds.
    public var duration: Int? {
        get { fields["duration"]?.integer }
        set { fields["duration"] = newValue.map { JSONValue($0) } }
    }

    /// Places the grain of a pencil, crayon, or watercolor.
    public var seed: Int? {
        get { fields["seed"]?.integer }
        set { fields["seed"] = newValue.map { JSONValue($0) } }
    }

    /// Shared by neighboring strokes that were drawn while still wet, which blend as one mark.
    public var wetGroup: UUID? {
        get { fields["wet"]?.string.flatMap(UUID.init) }
        set { fields["wet"] = newValue.map { .string($0.uuidString.lowercased()) } }
    }
}

extension StrokeChannel {
    fileprivate var isRequired: Bool {
        switch self {
        case .x, .y, .width: true
        default: false
        }
    }
}
