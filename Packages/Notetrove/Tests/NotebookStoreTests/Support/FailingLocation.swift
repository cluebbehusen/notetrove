import Foundation

@testable import NotebookStore

/// A location on which one kind of operation fails, or where something else happens at the same time.
struct FailingLocation: Location {
    enum Operation: CaseIterable {
        case copy, add, exchange, remove
    }

    let location: FolderLocation
    var failing: Operation?
    var afterAdding: @Sendable () throws -> Void = {}
    private let failure = FileError.failed(name: "test", code: EIO)

    func files(of notebook: NotebookReference) -> any NotebookFiles {
        let files = location.files(of: notebook)
        return failing == .exchange ? UnchangeableFiles(files: files, failure: failure) : files
    }

    func copy(_ notebook: NotebookReference, to url: URL) async throws(FileError) {
        guard failing != .copy else { throw failure }
        try await location.copy(notebook, to: url)
    }

    func add(_ package: URL, as notebook: NotebookReference) async throws(FileError) {
        guard failing != .add else { throw failure }
        try await location.add(package, as: notebook)
        do {
            try afterAdding()
        } catch {
            throw failure
        }
    }

    func remove(_ notebook: NotebookReference) async throws(FileError) {
        guard failing != .remove else { throw failure }
        try await location.remove(notebook)
    }

    func items(in folder: String) async throws(FileError) -> [LibraryItem] { try await location.items(in: folder) }
    func exists(_ notebook: NotebookReference) async -> Bool { await location.exists(notebook) }
    func addFolder(_ path: String) async throws(FileError) { try await location.addFolder(path) }
    func move(_ notebook: NotebookReference, to target: NotebookReference) async throws(FileError) {
        try await location.move(notebook, to: target)
    }
    var changes: AsyncStream<NotebookReference?> { location.changes }
    func resume() { location.resume() }
    func pause() { location.pause() }
}

private struct UnchangeableFiles: NotebookFiles {
    let files: any NotebookFiles
    let failure: FileError

    func list() async throws(FileError) -> [FileEntry] { try await files.list() }
    func read(_ entry: FileEntry) async throws(FileError) -> [UInt8] { throw failure }
    func copy(_ entry: FileEntry, to url: URL) async throws(FileError) { throw failure }
    func apply(_ changes: [FileChange]) async throws(FileError) { throw failure }
}
