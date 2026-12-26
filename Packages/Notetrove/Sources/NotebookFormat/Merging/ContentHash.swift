import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

/// The hashes that decide conflicts. Every implementation of the format has to compute the same values.
enum ContentHash {
    /// The SHA-256 of a page without the fields that only say which version of which page it is.
    static func of(_ page: Page) -> String {
        of(page.fields.removing(["id", "conflictOf", "clock", "merged"]))
    }

    static func of(_ pageList: PageList) -> String {
        of(pageList.fields.removing(["id", "clock", "merged"]))
    }

    private static func of(_ contents: JSONObject) -> String {
        sha256(JSONValue.object(contents).canonicalText)
    }

    private static func sha256(_ text: String) -> String {
        hexadecimal(SHA256.hash(data: Data(text.utf8)))
    }

    private static func hexadecimal(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
    }

    static func idOfCopy(of original: PageID, contents hash: String) -> PageID {
        PageID(uuid: uuid(namespace: original.uuid, name: hash))
    }

    /// The version 5 UUID with this namespace and name.
    static func uuid(namespace: UUID, name: String) -> UUID {
        var input = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        input.append(contentsOf: name.utf8)
        var bytes = Array(Insecure.SHA1.hash(data: input).prefix(16))
        bytes[6] = bytes[6] & 0x0F | 0x50
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// The name of a device's counter in a copy. With the original names, an old version of the original could
    /// replace an edit made to the copy.
    static func deviceInCopy(_ copy: PageID, _ device: DeviceID) -> DeviceID {
        let hash = SHA256.hash(data: Data("\(copy)/\(device)".utf8))
        return DeviceID(value: hash.prefix(4).reduce(0) { $0 << 8 | UInt32($1) })
    }
}
