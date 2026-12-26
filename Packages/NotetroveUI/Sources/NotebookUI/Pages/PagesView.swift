import NotebookEditing
import SwiftUI

struct PagesView: UIViewControllerRepresentable {
    let session: NotebookSession
    let tools: ToolModel
    let settings: AppSettings
    let editor: EditorState

    func makeUIViewController(context: Context) -> PagesController {
        PagesController(session: session, tools: tools, settings: settings, editor: editor)
    }

    func updateUIViewController(_ controller: PagesController, context: Context) {}
}
