public import Foundation

/// A folder on this device, in iCloud Drive, or of another service that appears in the Files app.
public struct FolderLocation: Location {
    private let root: URL
    private let presenter: FolderPresenter
    private let coordination: FileCoordination

    public init(_ root: URL) {
        self.root = root.standardizedFileURL
        presenter = FolderPresenter(root)
        coordination = FileCoordination(presenter: presenter)
    }

    public func items(in folder: String) async throws(FileError) -> [LibraryItem] {
        let root = root
        return try await coordination.read(url(folder)) { url in
            let keys: Set<URLResourceKey> = [.isDirectoryKey]
            let children = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: Array(keys),
                options: .skipsHiddenFiles
            )
            return try children.compactMap { child in
                let values = try child.resourceValues(forKeys: keys)
                guard values.isDirectory == true else { return nil }
                let path = Self.path(of: child, in: root)
                guard child.pathExtension == NotebookReference.fileExtension else { return .folder(path: path) }
                return .notebook(NotebookReference(path: path), modified: try Self.lastChange(of: child))
            }
        }
    }

    /// Saving a page replaces a file in the folder with the pages. The folder of the notebook doesn't change then.
    private static func lastChange(of package: URL) throws -> Date {
        let parts = [package, package.appending(path: "pages"), package.appending(path: "notebook.json")]
        return try parts.reduce(.distantPast) { latest, part in
            guard FileManager.default.fileExists(atPath: part.path) else { return latest }
            let values = try part.resourceValues(forKeys: [.contentModificationDateKey])
            return max(latest, values.contentModificationDate ?? .distantPast)
        }
    }

    public func files(of notebook: NotebookReference) -> any NotebookFiles {
        SharedNotebook(url: url(notebook.path), coordination: coordination)
    }

    public func exists(_ notebook: NotebookReference) async -> Bool {
        FileManager.default.fileExists(atPath: url(notebook.path).path)
    }

    public func add(_ package: URL, as notebook: NotebookReference) async throws(FileError) {
        try await coordination.write(url(notebook.path)) { target in
            try FileManager.default.copyItem(at: package, to: target)
        }
    }

    public func addFolder(_ path: String) async throws(FileError) {
        try await coordination.write(url(path)) { target in
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        }
    }

    public func move(_ notebook: NotebookReference, to target: NotebookReference) async throws(FileError) {
        let target = url(target.path)
        try await coordination.write(url(notebook.path), options: .forMoving) { source in
            try FileManager.default.moveItem(at: source, to: target)
        }
    }

    public func remove(_ notebook: NotebookReference) async throws(FileError) {
        let url = url(notebook.path)
        // The trash asks for access to the notebook by itself. It would wait forever for access that was given before.
        let isInTrash = try await coordination.withoutAccess(to: url) {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                return true
            } catch CocoaError.featureUnsupported {
                return false
            }
        }
        guard !isInTrash else { return }
        try await coordination.write(url, options: .forDeleting) { url in
            try FileManager.default.removeItem(at: url)
        }
    }

    public var changes: AsyncStream<NotebookReference?> {
        let root = root
        let source = presenter.changes
        return AsyncStream { continuation in
            let task = Task {
                for await url in source {
                    continuation.yield(Self.notebook(containing: url, in: root))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func resume() {
        presenter.start()
    }

    public func pause() {
        presenter.stop()
    }

    private func url(_ path: String) -> URL {
        root.appending(path: path, directoryHint: .isDirectory)
    }

    private static func path(of url: URL, in root: URL) -> String {
        let components = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return components.dropFirst(root.resolvingSymlinksInPath().pathComponents.count).joined(separator: "/")
    }

    /// The notebook that a changed file belongs to.
    static func notebook(containing url: URL, in root: URL) -> NotebookReference? {
        let components = path(of: url, in: root).split(separator: "/")
        let suffix = "." + NotebookReference.fileExtension
        guard let end = components.firstIndex(where: { $0.hasSuffix(suffix) }) else { return nil }
        return NotebookReference(path: components[...end].joined(separator: "/"))
    }
}
