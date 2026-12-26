/// Why a page or a page list can't be read or written. A file that can't be read must not be overwritten.
public enum DocumentError: Error, Hashable {
    case empty
    case tooLarge
    case damagedArchive
    case invalidJSON(JSONError)
    /// The text is valid JSON, but it isn't a document of the expected kind.
    case wrongKind
    /// Written by an app that uses a later version of the format. The document itself is intact.
    case newerVersion(String)
    case invalidField(String)
    /// The document has a value that would be different after reading it again.
    case notWritable
}
