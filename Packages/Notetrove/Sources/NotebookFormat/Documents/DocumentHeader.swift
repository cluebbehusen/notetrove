/// What pages and page lists have in common.
enum DocumentHeader {
    static let version = "0.1"

    static func check(_ json: JSONValue, kind: String) throws(DocumentError) -> (JSONObject, VersionVector) {
        guard let fields = json.object, fields["format"]?.string == kind else { throw .wrongKind }
        guard let version = fields["version"]?.string, let major = majorVersion(of: version) else {
            throw .invalidField("version")
        }
        guard major == majorVersion(of: Self.version) else { throw .newerVersion(version) }
        guard let clock = VersionVector(fields["clock"]) else { throw .invalidField("clock") }
        return (fields, clock)
    }

    private static func majorVersion(of version: String) -> Int? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy(isDigit) }) else { return nil }
        return Int(parts[0])
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }
}
