import Foundation
import NotebookFormat

/// Holds downloaded files until they are part of a notebook.
final class TemporaryFolder: Sendable {
    private let url = FileManager.default.temporaryDirectory.appending(path: "Notetrove-\(UUID().uuidString)")

    deinit {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            // The system empties the temporary directory by itself.
        }
    }

    /// `nil` if the contents of the file don't match its name.
    func copy(_ name: AssetName, _ entry: FileEntry, from files: any NotebookFiles) async throws -> URL? {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let target = url.appending(path: name.text)
        try await files.copy(entry, to: target)
        return try ContentDigest.matches(name, contentsOf: target) ? target : nil
    }
}
