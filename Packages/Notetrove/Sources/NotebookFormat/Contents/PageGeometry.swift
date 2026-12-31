/// A position on a page, in points from the top left corner.
public struct PagePoint: Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A rectangle on a page.
public struct PageRect: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init?(_ json: JSONValue?) {
        guard let numbers = json?.coordinates(count: 4) else { return nil }
        self.init(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }
}

/// Moves (x, y) to (a·x + c·y + e, b·x + d·y + f).
public struct PageTransform: Hashable, Sendable {
    public static let identity = PageTransform(a: 1, b: 0, c: 0, d: 1, e: 0, f: 0)

    public var a: Double
    public var b: Double
    public var c: Double
    public var d: Double
    public var e: Double
    public var f: Double

    public init(a: Double, b: Double, c: Double, d: Double, e: Double, f: Double) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.e = e
        self.f = f
    }

    init?(_ json: JSONValue) {
        guard let numbers = json.coordinates(count: 6) else { return nil }
        self.init(a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], e: numbers[4], f: numbers[5])
    }

    /// Whether the numbers are in the range that a file can have.
    public var canBeStored: Bool { [a, b, c, d, e, f].allSatisfy { $0.magnitude <= JSONValue.largestCoordinate } }

    /// Rounds the numbers that differ from `old`. The others stay as they are in the file.
    func json(replacing old: PageTransform) -> JSONValue {
        let pairs = zip([a, b, c, d, e, f], [old.a, old.b, old.c, old.d, old.e, old.f])
        return JSONValue(pairs.map { .number($0 == $1 ? $0 : $0.rounded(toDecimals: 6)) })
    }

    public func applied(to point: PagePoint) -> PagePoint {
        PagePoint(x: a * point.x + c * point.y + e, y: b * point.x + d * point.y + f)
    }
}

extension JSONValue {
    static let largestCoordinate = 1_000_000.0

    /// The numbers of an array with this many, if all are within the range of coordinates.
    func coordinates(count: Int) -> [Double]? {
        guard let elements, elements.count == count else { return nil }
        let numbers = elements.compactMap(\.number).filter { $0.magnitude <= Self.largestCoordinate }
        return numbers.count == count ? numbers : nil
    }
}

extension Double {
    func rounded(toDecimals count: Int) -> Double {
        var factor = 1.0
        for _ in 0..<count {
            factor *= 10
        }
        return (self * factor).rounded() / factor
    }
}
