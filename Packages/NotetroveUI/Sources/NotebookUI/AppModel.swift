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
    var openRevision: Int? { library.entries.first { $0.reference == reference }?.revision }
    var failure: Failure?
    let settings = AppSettings()
    var isShowingTutorial = false
    let tools = ToolModel()

    /// Whether to ask if the notebooks on this iPad should be moved to iCloud Drive.
    var isOfferingCloud = false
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
        let app = AppModel(folder, at: await folder.current())
        app.isOfferingCloud = await folder.canOfferCloud()
        return app
    }

    private init(_ folder: LibraryFolder, at place: LibraryFolder.Place) {
        self.folder = folder
        library = LibraryModel(place)
        failure = folder.failure
        isShowingTutorial = !settings.hasSeenTutorial
    }

    func open(_ reference: NotebookReference) async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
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
            let reference = library.freeReference(title: request.title, folder: request.folder)
            let notebook = Notebook.new(
                size: request.paper.size,
                pattern: request.paper.pattern.kind,
                by: DeviceID(value: .random(in: 1 ... .max))
            )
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

    func moveLibrary(to url: URL) async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        await library.sendUnsent()
        let old = library
        do {
            library = LibraryModel(try folder.choose(url))
            warnAboutUnsent(in: old)
        } catch {
            failure = Failure(title: "This folder cannot be used.", message: Wording.explanation(of: error))
        }
    }

    func useDevice() async {
        guard session == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        await library.sendUnsent()
        let old = library
        library = LibraryModel(folder.useDevice())
        warnAboutUnsent(in: old)
    }

    func warnAboutUnsent(in old: LibraryModel) {
        Task {
            await old.refresh()
            guard !old.unsent.isEmpty else { return }
            failure = Failure(
                title: "Some changes in “\(old.placeName)” are not synced yet.",
                message: "They will sync when you choose this folder again."
            )
        }
    }

    func pause() async {
        if let session, await session.finishWriting() {
            // Someone may continue on another device right away.
            await session.exchange()
        }
        for task in closing.values {
            await task.value
        }
        library.location.pause()
    }

    func resume() async {
        await updateLibrary()
        library.location.resume()
        // Nobody has reported what others have changed in the meantime.
        await session?.exchange()
        await library.refresh()
    }

    private func attempt(_ title: String, _ action: () async throws -> Void) async {
        do {
            try await action()
        } catch {
            failure = Failure(title: title, message: Wording.explanation(of: error))
        }
    }
}
