extension Library {
    /// Renames or moves a folder. The private copies of the notebooks in it follow.
    public func moveFolder(_ path: String, to target: String) async throws {
        try await location.moveFolder(path, to: target)
        do {
            for (folder, var record) in try copies.records() where record.place.isInside(path) {
                record.place = NotebookReference(path: target + record.place.path.dropFirst(path.count))
                try copies.write(record, in: folder)
            }
        } catch {
            // The folder has moved, so this isn't a failure. Opening a notebook finds its private copy by the id.
        }
    }

    /// Deletes a folder with everything in it. Nothing is deleted if edits in it can't be sent before.
    public func removeFolder(_ path: String) async throws {
        try await remove(copies.records().filter { $0.record.place.isInside(path) }) {
            try await location.removeFolder(path)
        }
    }
}
