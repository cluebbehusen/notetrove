import Foundation

/// The files next to the specification, which every implementation of the format is tested with.
enum FormatFolder {
    static let url = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../../../Format")
        .standardizedFileURL

    static func bytes(_ path: String) throws -> [UInt8] {
        [UInt8](try Data(contentsOf: url.appending(path: path)))
    }

    static let examples = ["Checkout Architecture", "Conformance", "Distributed Systems"]
}
