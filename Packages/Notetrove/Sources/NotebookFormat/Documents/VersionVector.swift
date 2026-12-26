/// Counts the edits each device has made to a document, so that two versions can be compared without trusting clocks.
public struct VersionVector: Hashable, Sendable {
    public enum Comparison: Sendable {
        case same
        case newer
        case older
        case conflicting
    }

    static let largestCounter = 1 << 53 - 1

    private var counters: [DeviceID: Int]

    /// Counters of zero are dropped, because a device that has made no edits is the same as an unknown device.
    init(_ counters: [DeviceID: Int]) {
        self.counters = counters.filter { $0.value > 0 }
    }

    public init() {
        counters = [:]
    }

    public subscript(device: DeviceID) -> Int {
        counters[device] ?? 0
    }

    public var devices: some Collection<DeviceID> {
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
    ///
    /// At the highest counter it stays the same. The edit is then settled like a conflict, which loses nothing.
    public func advanced(by device: DeviceID, above floor: VersionVector = VersionVector()) -> VersionVector {
        var next = self
        next.counters[device] = min(max(self[device], floor[device]) + 1, Self.largestCounter)
        return next
    }

    /// Gives every device another name. If two names coincide, the higher counter is kept.
    func renamingDevices(_ rename: (DeviceID) -> DeviceID) -> VersionVector {
        VersionVector(Dictionary(counters.map { (rename($0.key), $0.value) }, uniquingKeysWith: max))
    }
}

extension VersionVector {
    init?(_ json: JSONValue?) {
        guard let object = json?.object else { return nil }
        var counters: [DeviceID: Int] = [:]
        for key in object.keys {
            guard let device = DeviceID(key), let count = object[key]?.integer,
                (0...Self.largestCounter).contains(count)
            else { return nil }
            counters[device] = count
        }
        self.init(counters)
    }

    var json: JSONValue {
        var object = JSONObject()
        for device in counters.keys.sorted() {
            object[device.description] = JSONValue(self[device])
        }
        return .object(object)
    }
}
