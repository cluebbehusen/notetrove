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
    private(set) var openTitle = ""
    var failure: Failure?
    let settings = AppSettings()
    let tools = ToolModel()

    private let folder: LibraryFolder
    private var isClosing = false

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
        await attempt("“\(reference.title)” can’t be opened.") {
            let notebook = try await library.library.openNotebook(reference)
            session = await NotebookSession(notebook, in: library.library)
            openTitle = reference.title
        }
    }

    func create(_ request: NewNotebook) async {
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
            openTitle = reference.title
        }
    }

    /// Goes back to the library. The notebook stays open if something in it couldn't be saved.
    func close() async {
        guard let session, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        guard await session.close() else {
            failure = Failure(
                title: "“\(openTitle)” isn’t saved yet.",
                message: "The last changes are still open. " + Wording.explanation(of: session.saveError)
            )
            return
        }
        self.session = nil
        await library.refresh()
    }

    func moveLibrary(to url: URL) {
        do {
            library = LibraryModel(try folder.choose(url))
        } catch {
            failure = Failure(title: "This folder can’t be used.", message: Wording.explanation(of: error))
        }
    }

    func useDefaultLibrary() {
        library = LibraryModel(folder.useDefault())
    }

    func pause() async {
        // Someone may continue on another device right away.
        await session?.finishWriting()
        library.location.pause()
    }

    func resume() async {
        library.location.resume()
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
