import Foundation
import NotebookEditing
import NotebookFormat
import NotebookStore
import Observation

/// What the app is showing, and where its library is.
@Observable
final class AppModel {
    var library: LibraryModel
    /// The notebook that is open, `nil` in the library.
    private(set) var session: NotebookSession?
    var openTitle: String { reference?.title ?? "" }
    /// Another number whenever others have reported a change in the open notebook.
    var openRevision: Int? { library.allEntries.first { $0.reference == reference }?.revision }
    var failure: Failure?
    let settings = AppSettings()
    var isShowingTutorial = false
    /// One for each place that was in use. Two for the same place would work on the same private copies.
    private var libraries: [LibraryModel] = []
    let tools = ToolModel()

    /// The libraries in the places that aren't shown.
    var otherLibraries: [LibraryChoice] = []
    /// How far moving them has got, `nil` if nothing is moved.
    var move: Move?

    let folder: LibraryFolder
    private var reference: NotebookReference?
    /// While a notebook opens or the library changes. Someone can tap something else before that is done.
    var isBusy = false
    private var isClosing = false
    /// Notebooks that aren't shown anymore and still exchange their last changes.
    var closing: [NotebookReference: Task<Void, Never>] = [:]

    /// Something that didn't work, in words for the person who tried it.
    struct Failure: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    struct Move {
        var done = 0
        let total: Int
    }

    /// Finding iCloud Drive can take a few seconds the first time.
    static func start(_ folder: LibraryFolder = LibraryFolder()) async -> AppModel {
        AppModel(folder, at: await folder.current())
    }

    private init(_ folder: LibraryFolder, at place: LibraryFolder.Place) {
        self.folder = folder
        library = LibraryModel(place, in: folder)
        libraries = [library]
        failure = folder.failure
        isShowingTutorial = !settings.hasSeenTutorial
    }

    func open(_ reference: NotebookReference) async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        library.keep()
        await closing[reference]?.value
        await attempt("“\(reference.title)” cannot be opened.") {
            let notebook = try await library.library.openNotebook(reference)
            session = await NotebookSession(notebook, in: library.library)
            self.reference = reference
        }
    }

    func create(_ request: NewNotebook) async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        await attempt("The notebook could not be created.") {
            try await library.prepareLibrary(for: request.folder)
            let reference = library.freeReference(title: request.title, folder: request.folder)
            var notebook = Notebook.new(
                size: request.paper.size,
                pattern: request.paper.pattern.kind,
                by: DeviceID(value: .random(in: 1 ... .max))
            )
            notebook.pageList.cover = request.cover
            session = await NotebookSession(
                try await library.library.create(notebook, as: reference),
                in: library.library
            )
            self.reference = reference
        }
    }

    /// Goes back to the library. The notebook stays open if something in it couldn't be saved.
    func close() async {
        guard let session, let reference, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        guard await session.finishWriting() else {
            failure = Failure(
                title: "“\(reference.title)” is not saved yet.",
                message: Wording.explanation(of: session.saveError)
            )
            return
        }
        self.session = nil
        // Nobody has to wait for the library. Opening the same notebook again does, and moving it.
        closing[reference] = Task {
            _ = await session.close()
            closing[reference] = nil
            await library.refresh()
        }
        await updateLibrary()
        await library.refresh()
    }

    func pause() async {
        if let session, await session.finishWriting() {
            // Someone may continue on another device right away.
            await session.exchange()
        }
        await finishClosing()
        library.location.pause()
    }

    func resume() async {
        await updateLibrary()
        library.location.resume()
        // Nobody has reported what others have changed in the meantime.
        await session?.exchange()
        await library.refresh()
        await findOtherLibraries()
    }

    func library(at place: LibraryFolder.Place) -> LibraryModel {
        if let known = libraries.first(where: { $0.place.kind == place.kind && $0.place.url == place.url }) {
            return known
        }
        let new = LibraryModel(place, in: folder)
        libraries.append(new)
        return new
    }

    /// A notebook that still exchanges its last changes has to be finished before anything is moved.
    func finishClosing() async {
        for task in closing.values {
            await task.value
        }
    }

    func attempt(_ title: String, _ action: () async throws -> Void) async {
        do {
            try await action()
        } catch {
            failure = Failure(title: title, message: Wording.explanation(of: error))
        }
    }
}
