import Foundation
import NotebookEditing
import NotebookFormat
import NotebookStore
import Observation

/// A library, and everything else in the same place, as it is on disk.
///
/// There is one object for each place, because two for the same private copies wouldn't notice what the other saves.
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
        /// Everything in the library, also in its folders.
        case all
        case folder(String)
        /// Notebooks beside the libraries.
        case loose
    }

    let library: Library
    let location: FolderLocation
    let place: LibraryFolder.Place
    let covers: CoverStore
    /// The path of the library that is shown. It is empty if the place itself is the library.
    var root: String
    /// What is shown of it. `nil` if nothing is selected.
    var section: Section? = .recents
    /// Everything in this place, also in other libraries.
    private(set) var allEntries: [Entry] = []
    private(set) var allFolders: [String] = []
    /// `false` until the library has been read once, so that it doesn't look empty before.
    private(set) var isLoaded = false
    private(set) var failure: String?
    private(set) var unsent: Set<NotebookReference> = []
    private var revisions: [NotebookReference: Int] = [:]
    private var sharedRevision = 0
    let memory: LibraryFolder
    /// How often the place was read, and which of these times is shown.
    private var (startedRead, shownRead) = (0, 0)
    private var watches = 0

    /// The first library of someone who hasn't made one yet.
    nonisolated static let firstName = "Notebooks"

    init(_ place: LibraryFolder.Place, in memory: LibraryFolder) {
        self.place = place
        self.memory = memory
        root = place.holdsLibraries ? memory.shownLibrary(in: place) ?? Self.firstName : ""
        location = FolderLocation(place.url)
        library = Library(location, privateCopies: place.privateCopies)
        covers = CoverStore(library)
    }

    var name: String { root.isEmpty ? place.url.lastPathComponent : root }

    var entries: [Entry] { allEntries.filter { $0.reference.isInside(root) } }
    var folders: [String] { allFolders.filter { $0 != root && FolderPath.isSame($0, orInside: root) } }

    func entries(in section: Section) -> [Entry] {
        switch section {
        case .recents: entries.sorted { $0.modified > $1.modified }
        case .all: Self.byTitle(entries)
        case .folder(let folder): Self.byTitle(allEntries.filter { $0.reference.folder == folder })
        case .loose: place.holdsLibraries ? Self.byTitle(allEntries.filter { $0.reference.folder.isEmpty }) : []
        }
    }

    private static func byTitle(_ entries: [Entry]) -> [Entry] {
        entries.sorted { $0.reference.title.localizedStandardCompare($1.reference.title) == .orderedAscending }
    }

    /// Reads the library, and again whenever others change something in it.
    func watch() async {
        watches += 1
        let watch = watches
        // The app can have changed to another place. If it is already back here, the next one goes on.
        defer { if watch == watches { location.pause() } }
        do {
            try await library.cleanUp()
        } catch {
            failure = Wording.explanation(of: error)
        }
        await sendUnsent()
        guard !Task.isCancelled else { return }
        location.resume()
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

    /// To be called after the app has changed something. What was read before would show the old state again.
    func refreshAfterChange() async {
        shownRead = startedRead
        await refresh()
    }

    func refresh() async {
        startedRead += 1
        let read = startedRead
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
            guard read > shownRead else { return }
            shownRead = read
            allEntries = entries
            allFolders = folders.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            settle()
            if !isLoaded, self.entries.isEmpty, !self.entries(in: .loose).isEmpty { section = .loose }
            unsent = Set(try await library.unsentNotebooks())
            guard read == shownRead else { return }
            failure = nil
        } catch {
            guard read >= shownRead else { return }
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

    /// Makes a name out of what someone has typed. It isn't taken, and has a number after it if necessary.
    func freeReference(title: String, folder: String) -> NotebookReference {
        let name = FolderPath.fileName(title)
        return freeReference(named: name.isEmpty ? "Notebook" : name, in: folder)
    }

    private func freeReference(named base: String, in folder: String) -> NotebookReference {
        let taken = Set(allEntries.map { $0.reference.path.lowercased() })
        let names = [base] + (2...1000).map { "\(base) \($0)" }
        let references = names.map { NotebookReference(title: $0, folder: folder) }
        return references.first { !taken.contains($0.path.lowercased()) } ?? references[0]
    }

    func rename(_ reference: NotebookReference, to title: String) async throws {
        guard title != reference.title else { return }
        try await library.rename(reference, to: freeReference(title: title, folder: reference.folder))
        await refreshAfterChange()
    }

    func move(_ reference: NotebookReference, to folder: String) async throws {
        if FolderPath.isSame(folder, orInside: root) { try await addMissingLibrary(of: folder) }
        try await library.rename(reference, to: freeReference(named: reference.title, in: folder))
        await refreshAfterChange()
    }

    /// `nil` stands for the first page. Returns what has happened to pages that were changed on two devices.
    func setCover(_ cover: String?, of reference: NotebookReference) async throws -> [MergeNote] {
        let notebook = try await library.openNotebook(reference)
        let session = await NotebookSession(notebook, in: library)
        // Another device can have changed the cover since the notebook was open here.
        await session.exchange()
        if let error = session.exchangeError {
            switch error {
            case .sharedNotebookIsGone, .differentNotebook, .unreadablePageList:
                await library.close(notebook)
                throw error
            case .file, .changesNotSent, .notWritable, .keepsChanging:
                // It can be out of reach for a while. The cover waits in the private copy then, like writing does.
                break
            }
        }
        session.perform(.cover(cover))
        guard await session.close() else {
            await library.close(notebook)
            throw session.saveError ?? CocoaError(.fileWriteUnknown)
        }
        // Without a new revision, the card would keep its picture.
        revisions[reference, default: 0] += 1
        await refreshAfterChange()
        return session.notes
    }

    func delete(_ reference: NotebookReference) async throws {
        try await library.remove(reference)
        await refreshAfterChange()
    }
}
