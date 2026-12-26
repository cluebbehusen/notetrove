/// A property that changes along a stroke. Its values are stored as integers, each as the difference from the last.
enum StrokeChannel: String {
    case x
    case y
    case width = "w"
    case height = "h"

    private static let largestValue = 1_000_000
    private static let mostPoints = 100_000

    /// How many steps make up one point.
    var scale: Int {
        switch self {
        case .x, .y: 100
        case .width, .height: 1000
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
