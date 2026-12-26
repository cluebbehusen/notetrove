import CryptoKit
import Foundation
import NotebookFormat

struct ContentDigest: Hashable {
    private let digest: SHA256.Digest

    init(_ bytes: [UInt8]) {
        digest = SHA256.hash(data: bytes)
    }

    /// Whether a file has the contents that its name promises.
    static func matches(_ name: AssetName, contentsOf url: URL) throws -> Bool {
        let file = try FileHandle(forReadingFrom: url)
        defer { file.closeFile() }
        var hash = SHA256()
        while let data = try file.read(upToCount: 1 << 20), !data.isEmpty {
            hash.update(data: data)
        }
        let digits = hash.finalize().map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
        return name.text.hasPrefix(digits + ".")
    }
}
