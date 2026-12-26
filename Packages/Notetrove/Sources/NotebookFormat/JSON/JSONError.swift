public struct JSONError: Error, Hashable {
    public enum Reason: Sendable {
        case unexpectedEnd
        case unexpectedCharacter
        case invalidNumber
        case invalidText
        case duplicateKey
        case nestedTooDeeply
    }

    public let reason: Reason
    /// The position in the text, in bytes.
    public let offset: Int
}
