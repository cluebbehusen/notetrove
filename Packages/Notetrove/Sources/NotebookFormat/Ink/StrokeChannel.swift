/// A property that changes along a stroke. Its values are stored as integers, each as the difference from the last.
enum StrokeChannel: String, CaseIterable, Sendable {
    case x
    case y
    case width = "w"
    case height = "h"
    case angle
    case time = "t"
    case force
    case altitude
    case opacity
    case spread
    case threshold
    case jitter

    private static let largestValue = 1_000_000
    static let mostPoints = 100_000

    /// How many steps make up one point, second, or radian.
    var scale: Int {
        switch self {
        case .x, .y: 100
        default: 1000
        }
    }

    var property: any WritableKeyPath<StrokePoint, Double> & Sendable {
        switch self {
        case .x: \.x
        case .y: \.y
        case .width: \.width
        case .height: \.height
        case .angle: \.angle
        case .time: \.time
        case .force: \.force
        case .altitude: \.altitude
        case .opacity: \.opacity
        case .spread: \.spread
        case .threshold: \.threshold
        case .jitter: \.jitter
        }
    }

    /// The value at each point, in steps, or `nil` if the channel is damaged or missing.
    func steps(of stroke: JSONObject) -> [Int]? {
        guard let count = stroke["n"]?.integer, (1...Self.mostPoints).contains(count) else { return nil }
        switch stroke[rawValue] {
        case nil:
            return self == .height ? StrokeChannel.width.steps(of: stroke) : nil
        case .integers(let differences) where differences.count == count:
            return accumulated(differences)
        case let value?:
            guard let steps = value.integer, isAllowed(steps) else { return nil }
            return Array(repeating: steps, count: count)
        }
    }

    /// The stored form of the values at each point, or `nil` if one is out of range.
    func json(for values: [Double]) -> JSONValue? {
        let steps = values.compactMap { Int(exactly: ($0 * Double(scale)).rounded()) }.filter(isAllowed)
        guard steps.count == values.count, let first = steps.first else { return nil }
        if steps.allSatisfy({ $0 == first }) {
            return JSONValue(first)
        }
        return .integers([first] + zip(steps.dropFirst(), steps).map { $0 - $1 })
    }

    /// Stops at the first value that is out of range, so that a damaged file can't cause an overflow.
    private func accumulated(_ differences: [Int]) -> [Int]? {
        var steps: [Int] = []
        steps.reserveCapacity(differences.count)
        var total = 0
        for difference in differences {
            total += difference
            guard isAllowed(total) else { return nil }
            steps.append(total)
        }
        return steps
    }

    private func isAllowed(_ steps: Int) -> Bool {
        steps.magnitude <= Self.largestValue * scale
    }
}
