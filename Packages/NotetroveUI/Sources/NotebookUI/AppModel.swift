import Foundation
import NotebookEditing
import NotebookFormat
import NotebookStore
import Observation

/// What the app is showing, and where its library is.
@Observable
final class AppModel {
    private(set) var library: LibraryModel
    /// The notebook that is open, `nil` in the library.
    private(set) var session: NotebookSession?
    var openTitle: String { reference?.title ?? "" }
    var failure: Failure?
    let settings = AppSettings()
    let tools = ToolModel()

    private let folder: LibraryFolder
    private var reference: NotebookReference?
    /// Someone can tap a second notebook before the first one is open.
    private var isOpening = false
    private var isClosing = false
    /// Notebooks that aren't shown anymore and still exchange their last changes.
    private var closing: [NotebookReference: Task<Void, Never>] = [:]

    /// Something that didn't work, in words for the person who tried it.
    struct Failure: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    init(folder: LibraryFolder = LibraryFolder()) {
        self.folder = folder
        library = LibraryModel(folder.current())
        failure = folder.failure
    }

    func open(_ reference: NotebookReference) async {
        guard session == nil, !isOpening else { return }
        isOpening = true
        defer { isOpening = false }
        await closing[reference]?.value
        await attempt("“\(reference.title)” can’t be opened.") {
            let notebook = try await library.library.openNotebook(reference)
            session = await NotebookSession(notebook, in: library.library)
            self.reference = reference
        }
    }

    func create(_ request: NewNotebook) async {
        guard session == nil, !isOpening else { return }
        isOpening = true
        defer { isOpening = false }
        await attempt("The notebook can’t be created.") {
            let reference = library.freeReference(title: request.title, folder: request.folder)
            let notebook = Notebook.new(
                size: request.size,
                pattern: request.pattern,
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
                title: "“\(reference.title)” isn’t saved yet.",
                message: "The last changes are still open. " + Wording.explanation(of: session.saveError)
            )
            return
        }
        self.session = nil
        // Nobody has to wait for the library. Opening the same notebook again does.
        let library = library
        closing[reference] = Task {
            _ = await session.close()
            closing[reference] = nil
            await library.refresh()
        }
        await library.refresh()
    }

    func moveLibrary(to url: URL) async {
        await library.sendUnsent()
        let old = library
        do {
            library = LibraryModel(try folder.choose(url))
            warnAboutUnsent(in: old)
        } catch {
            failure = Failure(title: "This folder can’t be used.", message: Wording.explanation(of: error))
        }
    }

    func useDefaultLibrary() async {
        await library.sendUnsent()
        let old = library
        library = LibraryModel(folder.useDefault())
        warnAboutUnsent(in: old)
    }

    private func warnAboutUnsent(in old: LibraryModel) {
        Task {
            await old.refresh()
            guard !old.unsent.isEmpty else { return }
            failure = Failure(
                title: "Some changes in “\(old.placeName)” haven’t been sent.",
                message: "They stay on this iPad, and are sent when you choose this folder again."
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
