public import Foundation

/// The files of one notebook, wherever they are.
///
/// An implementation may be late, bring back an old version, or drop a file. It must never report a failed change as a
/// success, or leave out a file that it can't read.
public protocol NotebookFiles: Sendable {
    func list() async throws(FileError) -> [FileEntry]

    /// Fails with `changed` if the file is no longer the one in `entry`.
    func read(_ entry: FileEntry) async throws(FileError) -> [UInt8]

    /// The same for several files, in the same order. Asking for access takes longer than reading a page.
    func read(_ entries: [FileEntry]) async -> [Result<[UInt8], FileError>]

    /// Copies a file that can be too large to be read into memory.
    func copy(_ entry: FileEntry, to url: URL) async throws(FileError)

    /// Makes the changes in order and stops at the first that fails.
    func apply(_ changes: [FileChange]) async throws(FileError)
}

extension NotebookFiles {
    public func read(_ entries: [FileEntry]) async -> [Result<[UInt8], FileError>] {
        var results: [Result<[UInt8], FileError>] = []
        for entry in entries {
            do {
                results.append(.success(try await read(entry)))
            } catch {
                results.append(.failure(error))
            }
        }
        return results
    }
}

/// A file as it was found.
public struct FileEntry: Hashable, Sendable {
    /// The path in the notebook, for example `notebook.json` or `pages/<page id>.json.gz`.
    public let name: String
    /// Two entries with the same name and mark have the same contents.
    public let mark: String
    public let modified: Date
    /// Whether this is another version of the file, which a sync service keeps beside it after a conflict. Removing it
    /// tells the service that the conflict is settled.
    public let isConflictVersion: Bool

    public init(name: String, mark: String, modified: Date, isConflictVersion: Bool = false) {
        self.name = name
        self.mark = mark
        self.modified = modified
        self.isConflictVersion = isConflictVersion
    }
}

public enum FileChange: Sendable {
    /// Fails with `changed` if there is another file than the one it replaces, or any file if `replacing` is `nil`.
    case write(name: String, contents: [UInt8], replacing: FileEntry?)
    /// Adds a file whose name says what it contains, so it doesn't matter if it already exists.
    case addAsset(name: String, from: URL)
    /// Fails with `changed` if the file isn't the one in the entry anymore.
    case remove(FileEntry)
}

public enum FileError: Error, Hashable {
    /// Someone else has changed the file. The change has to be made again, based on the new version.
    case changed(String)
    case notFound(String)
    case notDownloaded(String)
    case tooLarge(String)
    case diskFull
    /// The folder can't be deleted, because nobody could get back what is in it.
    case notEmpty
    case failed(name: String, code: Int32)
}
