/// Counts the edits each device has made to a document, so that two versions can be compared without trusting clocks.
public struct VersionVector: Hashable, Sendable {
    public enum Comparison: Sendable {
        case same
        case newer
        case older
        case conflicting
    }

    private var counters: [String: Int]

    /// Counters of zero are dropped, because a device that has made no edits is the same as an unknown device.
    public init(_ counters: [String: Int] = [:]) {
        self.counters = counters.filter { $0.value > 0 }
    }

    public subscript(device: String) -> Int {
        counters[device] ?? 0
    }

    public var devices: some Collection<String> {
        counters.keys
    }

    public func compared(to other: VersionVector) -> Comparison {
        let isAhead = counters.contains { device, count in count > other[device] }
        let isBehind = other.counters.contains { device, count in count > self[device] }
        return switch (isAhead, isBehind) {
        case (false, false): .same
        case (true, false): .newer
        case (false, true): .older
        case (true, true): .conflicting
        }
    }

    public func merged(with other: VersionVector) -> VersionVector {
        VersionVector(counters.merging(other.counters, uniquingKeysWith: max))
    }

    /// The version after an edit by `device`. Its counter also exceeds the one in `floor`, so that a device never
    /// uses a number twice after an edit it had made was deleted.
    public func advanced(by device: String, above floor: VersionVector = VersionVector()) -> VersionVector {
        var next = self
        next.counters[device] = max(self[device], floor[device]) + 1
        return next
    }
}
