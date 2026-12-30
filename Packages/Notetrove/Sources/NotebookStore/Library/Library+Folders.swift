extension Library {
    /// Renames or moves a folder. The private copies of the notebooks in it follow.
    ///
    /// If one of them can't, the folder goes back. Edits that haven't been sent would be left behind otherwise.
    public func moveFolder(_ path: String, to target: String) async throws {
        let known = try copies.records().filter { $0.record.place.isInside(path) }
        try await location.moveFolder(path, to: target)
        do {
            for (folder, var record) in try copies.records() where record.place.isInside(path) {
                record.place = NotebookReference(path: target + record.place.path.dropFirst(path.count))
                try copies.write(record, in: folder)
            }
        } catch {
            try await location.moveFolder(target, to: path)
            for (folder, record) in known {
                try copies.write(record, in: folder)
            }
            throw error
        }
    }

    /// Deletes a folder with everything in it. Nothing is deleted if edits in it can't be sent before.
    public func removeFolder(_ path: String) async throws {
        try await remove(copies.records().filter { $0.record.place.isInside(path) }) {
            try await location.removeFolder(path)
        }
    }
}
