public import Foundation

/// Eight lowercase hexadecimal digits. Devices and strokes are identified this way.
public protocol ShortIdentifier: Hashable, Comparable, Sendable, CustomStringConvertible {
    var value: UInt32 { get }
    init(value: UInt32)
}

extension ShortIdentifier {
    public init?(_ text: String) {
        guard let value = UInt32(text, radix: 16) else { return nil }
        self.init(value: value)
        guard description == text else { return nil }
    }

    public var description: String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: 8 - digits.count) + digits
    }

    public static func < (left: Self, right: Self) -> Bool {
        left.value < right.value
    }
}

/// A place where notebooks are edited, for example the app on one iPad.
public struct DeviceID: ShortIdentifier {
    public let value: UInt32

    public init(value: UInt32) {
        self.value = value
    }
}

/// A stroke among the strokes of its page.
public struct StrokeID: ShortIdentifier {
    public let value: UInt32

    public init(value: UInt32) {
        self.value = value
    }
}

/// A UUID, written in lowercase. Notebooks, pages, and items are identified this way.
public protocol LongIdentifier: Hashable, Comparable, Sendable, CustomStringConvertible {
    var uuid: UUID { get }
    init(uuid: UUID)
}

extension LongIdentifier {
    public init?(_ text: String) {
        guard let uuid = UUID(uuidString: text) else { return nil }
        self.init(uuid: uuid)
        guard description == text else { return nil }
    }

    public var description: String {
        uuid.uuidString.lowercased()
    }

    public static func < (left: Self, right: Self) -> Bool {
        left.description < right.description
    }
}

public struct NotebookID: LongIdentifier {
    public let uuid: UUID

    public init(uuid: UUID = UUID()) {
        self.uuid = uuid
    }
}

/// An item among the items of its page, such as a layer of ink or a shape.
public struct ItemID: LongIdentifier {
    public let uuid: UUID

    public init(uuid: UUID = UUID()) {
        self.uuid = uuid
    }
}

public struct PageID: LongIdentifier {
    public let uuid: UUID

    public init(uuid: UUID = UUID()) {
        self.uuid = uuid
    }
}
