import NotebookStore

extension LibraryModel {
    /// How many notebooks are in a folder and in the folders in there.
    func notebookCount(in folder: String) -> Int {
        entries.count { $0.reference.isInside(folder) }
    }

    /// Where a folder can be moved to. The library itself has an empty path.
    func targets(for folder: String) -> [String] {
        ([""] + folders).filter { !FolderPath.isSame($0, orInside: folder) && $0 != FolderPath.parent(of: folder) }
    }

    /// Returns the path of the new folder, or `nil` if the name is empty.
    func addFolder(_ name: String, in parent: String) async throws -> String? {
        let name = FolderPath.fileName(name)
        guard !name.isEmpty else { return nil }
        let path = freeFolder(name, in: parent)
        try await location.addFolder(path)
        await refresh()
        return path
    }

    /// Returns the new path.
    func renameFolder(_ path: String, to name: String) async throws -> String {
        let name = FolderPath.fileName(name)
        guard !name.isEmpty, name != FolderPath.name(of: path) else { return path }
        return try await changePath(of: path, to: freeFolder(name, in: FolderPath.parent(of: path), besides: path))
    }

    /// Returns the new path.
    func moveFolder(_ path: String, to parent: String) async throws -> String {
        try await changePath(of: path, to: freeFolder(FolderPath.name(of: path), in: parent))
    }

    private func changePath(of path: String, to target: String) async throws -> String {
        try await library.moveFolder(path, to: target)
        await refresh()
        return target
    }

    func deleteFolder(_ path: String) async throws {
        try await library.removeFolder(path)
        await refresh()
    }

    /// A path that isn't taken, with a number after it if necessary. `current` is the folder that gets the new path.
    private func freeFolder(_ name: String, in parent: String, besides current: String? = nil) -> String {
        let taken = Set(folders.filter { $0 != current }.map { $0.lowercased() })
        let paths = ([name] + (2...1000).map { "\(name) \($0)" }).map { FolderPath.joining(parent, $0) }
        return paths.first { !taken.contains($0.lowercased()) } ?? paths[0]
    }
}
