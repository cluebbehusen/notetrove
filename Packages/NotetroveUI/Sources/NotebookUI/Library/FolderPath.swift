import Foundation
import NotebookStore

/// The path of a folder in its library, for example `Physics/Labs`. The library itself has an empty path.
nonisolated enum FolderPath {
    static func name(of path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    static func parent(of path: String) -> String {
        path.split(separator: "/").dropLast().joined(separator: "/")
    }

    static func depth(of path: String) -> Int {
        path.split(separator: "/").count
    }

    static func joining(_ parent: String, _ name: String) -> String {
        parent.isEmpty ? name : "\(parent)/\(name)"
    }

    static func isSame(_ path: String, orInside folder: String) -> Bool {
        path == folder || folder.isEmpty || path.hasPrefix(folder + "/")
    }

    /// What is left of a name that someone has typed when it is used for a file. It can be empty.
    ///
    /// Everything that starts with a dot is hidden, and a folder that ends like a notebook would be taken for one.
    static func fileName(_ text: String) -> String {
        let suffix = "." + NotebookReference.fileExtension
        var name = String(
            text.replacing("/", with: "-").replacing(":", with: "-")
                .drop { $0 == "." || $0.isWhitespace }
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        while name.lowercased().hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return name
    }
}
