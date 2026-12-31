import NotebookStore

/// Changing what is in the library. What doesn't work is reported in `failure`.
extension AppModel {
    /// Returns the path of the new folder.
    @discardableResult
    func addFolder(_ name: String, in parent: String) async -> String? {
        await change("The folder could not be added.") { try await $0.addFolder(name, in: parent) } ?? nil
    }

    /// Returns the new path, or `nil` if the folder still has the old one.
    @discardableResult
    func renameFolder(_ path: String, to name: String) async -> String? {
        await change("“\(FolderPath.name(of: path))” could not be renamed.") {
            try await $0.renameFolder(path, to: name)
        }
    }

    /// Returns the new path, or `nil` if the folder still has the old one.
    @discardableResult
    func moveFolder(_ path: String, to parent: String) async -> String? {
        await change("“\(FolderPath.name(of: path))” could not be moved.") {
            try await $0.moveFolder(path, to: parent)
        }
    }

    /// Returns whether the folder is gone.
    @discardableResult
    func deleteFolder(_ path: String) async -> Bool {
        await change("“\(FolderPath.name(of: path))” could not be deleted.") {
            try await $0.deleteFolder(path)
            return true
        } ?? false
    }

    /// `nil` stands for the first page.
    func setCover(_ cover: String?, of reference: NotebookReference) async {
        let notes = await change("The cover of “\(reference.title)” could not be changed.") {
            try await $0.setCover(cover, of: reference)
        }
        // The editor would say so, but it only hears about what happens while the notebook is open.
        if let notice = notes.flatMap(Wording.keptVersions) {
            failure = Failure(title: notice, message: "Both versions were kept.")
        }
    }

    /// Nothing can be opened meanwhile. A notebook that still exchanges its last changes would write to its old place, so
    /// this waits for it.
    @discardableResult
    func change<Value>(_ title: String, _ action: (LibraryModel) async throws -> Value) async -> Value? {
        guard session == nil, !isBusy else { return nil }
        isBusy = true
        defer { isBusy = false }
        await finishClosing()
        do {
            return try await action(library)
        } catch {
            failure = Failure(title: title, message: Wording.explanation(of: error))
            await library.refresh()
            return nil
        }
    }
}
