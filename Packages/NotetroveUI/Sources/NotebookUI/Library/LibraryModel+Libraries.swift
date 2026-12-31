import NotebookStore

/// The libraries in a place. Each folder that is directly in it is one.
extension LibraryModel {
    var libraries: [String] {
        place.holdsLibraries ? allFolders.filter { !$0.contains("/") } : []
    }

    /// Whether there is a folder for the library. The first one gets it with its first notebook or folder.
    var isAdded: Bool { root.isEmpty || allFolders.contains(root) }

    /// How a path is called in the library that is shown.
    func label(for path: String) -> String {
        path == root ? name : String(path.dropFirst(root.isEmpty ? 0 : root.count + 1))
    }

    /// Shows another library in this place, also the next time.
    func show(_ name: String) {
        guard place.holdsLibraries else { return }
        memory.remember(name, in: place)
        change(to: name)
    }

    /// To be called when someone begins to do something in the library, so that it isn't replaced by the last one.
    func keep() {
        if place.holdsLibraries, isAdded { memory.remember(root, in: place) }
    }

    /// Whether a notebook can be moved to a library. Another device can have renamed it.
    func holds(_ library: String) -> Bool {
        libraries.contains(library) || libraries.isEmpty && library == Self.firstName
    }

    private func change(to name: String) {
        guard name != root else { return }
        root = name
        section = .recents
    }

    /// While a library was still empty, the app may have changed to what isn't in one.
    func showLibrary() {
        if section == .loose { section = .recents }
    }

    /// Another device can have added, renamed, or deleted a library. The one that someone has used last is shown as soon as
    /// it is there.
    func settle() {
        let libraries = libraries
        if let last = memory.shownLibrary(in: place), libraries.contains(last) {
            change(to: last)
        } else if place.holdsLibraries, !libraries.contains(root) {
            change(to: libraries.first ?? Self.firstName)
        }
        switch section {
        case .folder(let folder) where !folders.contains(folder): section = .recents
        case .loose where entries(in: .loose).isEmpty: section = .recents
        default: break
        }
    }

    /// Returns the name of the new library, or `nil` if the name is empty.
    func addLibrary(_ name: String) async throws -> String? {
        let name = FolderPath.fileName(name)
        guard !name.isEmpty else { return nil }
        if !isLoaded { await refresh() }
        let free = freeFolder(name, in: "")
        try await location.addFolder(free)
        show(free)
        await refreshAfterChange()
        return free
    }

    /// Prepares for something new in a folder, and shows its library from now on.
    func prepareLibrary(for folder: String) async throws {
        try await addMissingLibrary(of: folder)
        if let name = Self.library(of: folder) { show(name) }
    }

    /// The first library has no folder before something goes into it.
    func addMissingLibrary(of folder: String) async throws {
        guard place.holdsLibraries, let name = Self.library(of: folder) else { return }
        if try await !location.items(in: "").contains(.folder(path: name)) {
            try await location.addFolder(name)
        }
    }

    private static func library(of folder: String) -> String? {
        folder.split(separator: "/").first.map(String.init)
    }
}
