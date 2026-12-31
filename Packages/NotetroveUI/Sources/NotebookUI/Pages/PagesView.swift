import NotebookEditing
import NotebookFormat
import SwiftUI

struct PagesView: UIViewControllerRepresentable {
    let session: NotebookSession
    let tools: ToolModel
    let settings: AppSettings
    let editor: EditorState
    /// A canvas that is shown instead of all pages.
    var canvas: PageID?
    /// Whether something else lies on top.
    var isCovered = false

    func makeUIViewController(context: Context) -> PagesController {
        PagesController(session: session, tools: tools, settings: settings, editor: editor, canvas: canvas)
    }

    func updateUIViewController(_ controller: PagesController, context: Context) {
        controller.isCovered = isCovered
    }
}
