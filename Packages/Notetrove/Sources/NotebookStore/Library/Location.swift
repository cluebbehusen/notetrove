public import Foundation

/// Where a notebook is in its library, for example `Physics/Mechanics.notetrove`.
public struct NotebookReference: Hashable, Sendable, Codable {
    public static let fileExtension = "notetrove"

    public let path: String

    public init(path: String) {
        self.path = path
    }

    public init(title: String, folder: String = "") {
        path = (folder.isEmpty ? "" : folder + "/") + title + "." + Self.fileExtension
    }

    public var title: String {
        String((path.split(separator: "/").last ?? "").dropLast(Self.fileExtension.count + 1))
    }

    /// The path of the folder that contains it, or an empty text at the top level.
    public var folder: String {
        path.split(separator: "/").dropLast().joined(separator: "/")
    }

    /// Whether it is somewhere in a folder, also in one of the folders in there.
    public func isInside(_ folder: String) -> Bool {
        folder.isEmpty || path.hasPrefix(folder + "/")
    }
}

public enum LibraryItem: Hashable, Sendable {
    case notebook(NotebookReference, modified: Date)
    case folder(path: String)
}

/// A place that holds notebooks. The editor doesn't know which kind of place it is.
public protocol Location: Sendable {
    /// Notebooks and folders directly in a folder. `folder` is empty for the top level.
    func items(in folder: String) async throws(FileError) -> [LibraryItem]
    func files(of notebook: NotebookReference) -> any NotebookFiles
    func exists(_ notebook: NotebookReference) async -> Bool

    /// Adds a finished notebook. Fails if there is something at this place already.
    func add(_ package: URL, as notebook: NotebookReference) async throws(FileError)
    /// Copies everything in a notebook, also files that the app doesn't know.
    func copy(_ notebook: NotebookReference, to url: URL) async throws(FileError)
    func addFolder(_ path: String) async throws(FileError)
    func move(_ notebook: NotebookReference, to target: NotebookReference) async throws(FileError)
    /// Puts the notebook where the person can still get it back, if there is such a place.
    func remove(_ notebook: NotebookReference) async throws(FileError)
    /// Renames or moves a folder with everything in it. Fails if there is something at the target already.
    func moveFolder(_ path: String, to target: String) async throws(FileError)
    /// The same as for a notebook, with everything in the folder. Without a trash, only an empty folder is deleted.
    func removeFolder(_ path: String) async throws(FileError)

    /// Notebooks or folders that others may have changed. `nil` stands for anything.
    var changes: AsyncStream<NotebookReference?> { get }
    /// Changes are only reported between `resume` and `pause`. The app has to pause in the background.
    func resume()
    func pause()
}
