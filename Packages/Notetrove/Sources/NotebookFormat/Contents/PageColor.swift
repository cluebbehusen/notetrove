/// An sRGB color, not premultiplied. It is the color on a light page.
public struct PageColor: Hashable, Sendable {
    public static let black = PageColor(rgba: 0x0000_00FF)
    public static let white = PageColor(rgba: 0xFFFF_FFFF)

    /// Eight bits each for red, green, blue, and opacity.
    public let rgba: UInt32

    public init(rgba: UInt32) {
        self.rgba = rgba
    }

    /// Reads `#RRGGBBAA`, in uppercase.
    public init?(_ text: String) {
        guard let rgba = UInt32(text.dropFirst(), radix: 16) else { return nil }
        self.init(rgba: rgba)
        guard self.text == text else { return nil }
    }

    public var text: String {
        let digits = String(rgba, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: 8 - digits.count) + digits
    }
}
