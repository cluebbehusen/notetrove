public import NotebookFormat

/// Lets tests write `"a"` for the device `aaaaaaaa`.
extension DeviceID: ExpressibleByStringLiteral {
    public init(stringLiteral letter: String) {
        self.init(value: UInt32(String(repeating: letter, count: 8), radix: 16) ?? 0)
    }
}

extension PageID {
    public static func numbered(_ number: Int) -> PageID {
        guard let id = PageID("aaaaaaaa-0000-4000-8000-00000000000\(number)") else {
            preconditionFailure("needs a single digit")
        }
        return id
    }
}

extension ItemID {
    public static func numbered(_ number: Int) -> ItemID {
        guard let id = ItemID("eeeeeeee-0000-4000-8000-00000000000\(number)") else {
            preconditionFailure("needs a single digit")
        }
        return id
    }
}
