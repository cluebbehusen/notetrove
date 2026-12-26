import Foundation
import NotebookStore
import Observation

/// The notebooks and folders of a library, as they are on disk.
@Observable
final class LibraryModel {
    struct Entry: Identifiable, Hashable {
        let reference: NotebookReference
        let modified: Date
        /// How often others have reported a change. Not every program updates the date of the folder.
        let revision: Int
        var id: NotebookReference { reference }
    }

    enum Section: Hashable {
        case recents
        case folder(String)
    }

    let library: Library
    let location: FolderLocation
    let place: LibraryFolder.Place
    let covers: CoverStore
    private(set) var entries: [Entry] = []
    private(set) var folders: [String] = []
    /// `false` until the library has been read once, so that it doesn't look empty before.
    private(set) var isLoaded = false
    private(set) var failure: String?
    private(set) var unsent: Set<NotebookReference> = []
    private var revisions: [NotebookReference: Int] = [:]
    private var sharedRevision = 0

    init(_ place: LibraryFolder.Place) {
        self.place = place
        location = FolderLocation(place.url)
        library = Library(location, privateCopies: place.privateCopies)
        covers = CoverStore(library)
    }

    var placeName: String {
        switch place.kind {
        case .cloud: "iCloud Drive"
        case .device: "On This iPad"
        case .chosen: place.url.lastPathComponent
        }
    }

    func entries(in section: Section) -> [Entry] {
        switch section {
        case .recents: entries.sorted { $0.modified > $1.modified }
        case .folder(let folder):
            entries.filter { $0.reference.folder == folder }
                .sorted { $0.reference.title.localizedStandardCompare($1.reference.title) == .orderedAscending }
        }
    }

    /// Reads the library, and again whenever others change something in it.
    func watch() async {
        do {
            try await library.cleanUp()
        } catch {
            failure = Wording.explanation(of: error)
        }
        await sendUnsent()
        location.resume()
        // The app can have changed to another library.
        defer { location.pause() }
        await refresh()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.followFolder() }
            if place.kind == .cloud {
                group.addTask { await self.followCloud() }
            }
        }
    }

    private func followFolder() async {
        for await change in location.changes {
            if let change {
                revisions[change, default: 0] += 1
            } else {
                sharedRevision += 1
            }
            await refresh()
        }
    }

    private func followCloud() async {
        for await urls in CloudQuery().changes {
            for notebook in Set(urls.compactMap(location.notebook(containing:))) {
                revisions[notebook, default: 0] += 1
            }
            await refresh()
        }
    }

    func refresh() async {
        do {
            var entries: [Entry] = []
            var folders: [String] = []
            var waiting = [""]
            while let folder = waiting.popLast() {
                for item in try await location.items(in: folder) {
                    switch item {
                    case .notebook(let reference, let modified):
                        let revision = sharedRevision + revisions[reference, default: 0]
                        entries.append(Entry(reference: reference, modified: modified, revision: revision))
                    case .folder(let path):
                        folders.append(path)
                        waiting.append(path)
                    }
                }
            }
            self.entries = entries
            self.folders = folders.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            unsent = Set(try await library.unsentNotebooks())
            failure = nil
        } catch {
            failure = Wording.explanation(of: error)
        }
        isLoaded = true
    }

    /// Sends what was still waiting when the app was closed the last time.
    func sendUnsent() async {
        do {
            for reference in try await library.unsentNotebooks() {
                await send(reference)
            }
        } catch {
            failure = Wording.explanation(of: error)
        }
    }

    private func send(_ reference: NotebookReference) async {
        do {
            let notebook = try await library.openNotebook(reference)
            do {
                _ = try await library.exchange(notebook)
            } catch {
                // It stays marked as waiting in the library, and opening it says why.
            }
            await library.close(notebook)
        } catch {
            // The same. The other notebooks don't have to wait for this one.
        }
    }

    /// A name that isn't taken, with a number after it if necessary.
    func freeReference(title: String, folder: String) -> NotebookReference {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines).replacing("/", with: "-").replacing(
            ":",
            with: "-"
        )
        let base = name.isEmpty ? "Notebook" : name
        let taken = Set(entries.map { $0.reference.path.lowercased() })
        let names = [base] + (2...1000).map { "\(base) \($0)" }
        let references = names.map { NotebookReference(title: $0, folder: folder) }
        return references.first { !taken.contains($0.path.lowercased()) } ?? references[0]
    }

    func rename(_ reference: NotebookReference, to title: String) async throws {
        guard title != reference.title else { return }
        try await library.rename(reference, to: freeReference(title: title, folder: reference.folder))
        await refresh()
    }

    func move(_ reference: NotebookReference, to folder: String) async throws {
        try await library.rename(reference, to: freeReference(title: reference.title, folder: folder))
        await refresh()
    }

    func delete(_ reference: NotebookReference) async throws {
        try await library.remove(reference)
        await refresh()
    }

    func addFolder(_ name: String) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines).replacing("/", with: "-")
        guard !name.isEmpty else { return }
        try await location.addFolder(name)
        await refresh()
    }
}
