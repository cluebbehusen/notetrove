/// An outline of lines and curves, written like the path data of SVG. See section 9 of the specification.
public struct PathData: Hashable, Sendable {
    public enum Element: Hashable, Sendable {
        case move(PagePoint)
        case line(PagePoint)
        case quadratic(PagePoint, PagePoint)
        case cubic(PagePoint, PagePoint, PagePoint)
        case close

        /// The same line or curve with another end.
        public func ending(at point: PagePoint) -> Element {
            switch self {
            case .move: .move(point)
            case .line: .line(point)
            case .quadratic(let control, _): .quadratic(control, point)
            case .cubic(let first, let second, _): .cubic(first, second, point)
            case .close: .close
            }
        }
    }

    /// Whether this is one line that isn't closed.
    var isOpenLine: Bool {
        elements.count > 1
            && elements.dropFirst().allSatisfy { element in
                switch element {
                case .line, .quadratic, .cubic: true
                case .move, .close: false
                }
            }
    }

    public let elements: [Element]

    public init(_ elements: [Element]) {
        self.elements = elements
    }

    /// `nil` if the text contains anything but the allowed commands with the right number of coordinates.
    public init?(_ text: String) {
        var scanner = PathScanner(text)
        var elements: [Element] = []
        while let command = scanner.nextCommand() {
            guard elements.isEmpty == false || command == "M", let element = scanner.element(for: command) else {
                return nil
            }
            elements.append(element)
        }
        guard scanner.isAtEnd, !elements.isEmpty else { return nil }
        self.init(elements)
    }

    public var text: String {
        elements.map(Self.text).joined()
    }

    /// The points of all elements in order, including those that only pull at a curve.
    public var points: [PagePoint] {
        elements.flatMap { element -> [PagePoint] in
            switch element {
            case .move(let point), .line(let point): [point]
            case .quadratic(let control, let end): [control, end]
            case .cubic(let first, let second, let end): [first, second, end]
            case .close: []
            }
        }
    }

    public func map(_ move: (PagePoint) -> PagePoint) -> PathData {
        PathData(
            elements.map { element in
                switch element {
                case .move(let point): .move(move(point))
                case .line(let point): .line(move(point))
                case .quadratic(let control, let end): .quadratic(move(control), move(end))
                case .cubic(let first, let second, let end): .cubic(move(first), move(second), move(end))
                case .close: .close
                }
            }
        )
    }

    private static func text(for element: Element) -> String {
        switch element {
        case .move(let point): "M" + text(for: [point])
        case .line(let point): "L" + text(for: [point])
        case .quadratic(let control, let end): "Q" + text(for: [control, end])
        case .cubic(let first, let second, let end): "C" + text(for: [first, second, end])
        case .close: "Z"
        }
    }

    private static func text(for points: [PagePoint]) -> String {
        points.flatMap { [$0.x, $0.y] }.map { $0.rounded(toDecimals: 3).decimalText }.joined(separator: " ")
    }
}

private struct PathScanner {
    private let bytes: [UInt8]
    private var position = 0

    init(_ text: String) {
        bytes = Array(text.utf8)
        skipSpace()
    }

    var isAtEnd: Bool {
        position == bytes.count
    }

    mutating func nextCommand() -> Unicode.Scalar? {
        guard !isAtEnd else { return nil }
        defer {
            position += 1
            skipSpace()
        }
        return Unicode.Scalar(bytes[position])
    }

    mutating func element(for command: Unicode.Scalar) -> PathData.Element? {
        switch command {
        case "M": points(1).map { .move($0[0]) }
        case "L": points(1).map { .line($0[0]) }
        case "Q": points(2).map { .quadratic($0[0], $0[1]) }
        case "C": points(3).map { .cubic($0[0], $0[1], $0[2]) }
        case "Z": .close
        default: nil
        }
    }

    private mutating func points(_ count: Int) -> [PagePoint]? {
        var numbers: [Double] = []
        for index in 0..<(2 * count) {
            if index > 0, !skipSeparator() { return nil }
            guard let number = number() else { return nil }
            numbers.append(number)
        }
        skipSpace()
        return stride(from: 0, to: numbers.count, by: 2).map { PagePoint(x: numbers[$0], y: numbers[$0 + 1]) }
    }

    private mutating func number() -> Double? {
        let start = position
        skip {
            $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: ".") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0)
        }
        let text = String(decoding: bytes[start..<position], as: UTF8.self)
        guard text.first != ".", text.last != ".", !text.hasPrefix("-."), let number = Double(text),
            number.magnitude <= JSONValue.largestCoordinate
        else { return nil }
        return number
    }

    private mutating func skipSpace() {
        skip { [UInt8(ascii: " "), UInt8(ascii: "\n"), UInt8(ascii: "\t"), UInt8(ascii: "\r")].contains($0) }
    }

    /// Returns whether there was a separator.
    private mutating func skipSeparator() -> Bool {
        let start = position
        skipSpace()
        skip { $0 == UInt8(ascii: ",") }
        skipSpace()
        return position > start
    }

    private mutating func skip(while condition: (UInt8) -> Bool) {
        while position < bytes.count, condition(bytes[position]) {
            position += 1
        }
    }
}
