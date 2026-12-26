/// A text that only equals texts with the same code points.
///
/// Its hash is that of the string, which is the same for more texts than are equal here.
struct ExactText: Hashable, Sendable {
    let string: String

    init(_ string: String) {
        self.string = string
    }

    static func == (left: ExactText, right: ExactText) -> Bool {
        left.string.utf8.elementsEqual(right.string.utf8)
    }
}
