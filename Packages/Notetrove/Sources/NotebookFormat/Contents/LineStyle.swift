/// How an outline or a connector is drawn.
public struct LineStyle: Hashable, Sendable {
    /// Dashes are measured in widths of the line.
    public enum Dash: String, CaseIterable, Sendable {
        case solid, dashed, dotted
    }

    public var color: PageColor
    public var width: Double
    public var dash: Dash

    public init(color: PageColor, width: Double, dash: Dash = .solid) {
        self.color = color
        self.width = width
        self.dash = dash
    }

    /// `nil` if the color or the width is missing or invalid. An unknown dash is drawn as a solid line.
    init?(_ json: JSONValue) {
        guard let fields = json.object, let color = fields["color"]?.string.flatMap(PageColor.init),
            let width = fields["width"]?.number, (0...JSONValue.largestCoordinate).contains(width)
        else { return nil }
        self.init(color: color, width: width, dash: fields["dash"]?.string.flatMap(Dash.init) ?? .solid)
    }

    /// `old` is what is in the file. Its unknown fields stay.
    func json(replacing old: JSONValue?) -> JSONValue {
        var fields = old?.object ?? [:]
        fields["color"] = .string(color.text)
        fields["width"] = .rounded(width)
        fields["dash"] = dash == .solid ? nil : .string(dash.rawValue)
        return .object(fields)
    }
}

extension JSONValue {
    /// A length or a coordinate. More decimals would only make the file larger.
    static func rounded(_ number: Double) -> JSONValue {
        .number(number.rounded(toDecimals: 3))
    }

    init(_ point: PagePoint) {
        self.init([.rounded(point.x), .rounded(point.y)])
    }

    /// A position from 0 to 1. It is multiplied by the size of something, so it needs more decimals.
    init(relative point: PagePoint) {
        self.init([point.x, point.y].map { .number($0.rounded(toDecimals: 6)) })
    }

    init(_ rect: PageRect) {
        self.init([rect.x, rect.y, rect.width, rect.height].map(JSONValue.rounded))
    }
}

extension JSONObject {
    /// Changes a field of an item, and removes what other software has added to it, since it may no longer fit.
    mutating func change(_ field: String, to value: JSONValue?) {
        self[field] = value
        self["ext"] = nil
    }
}
