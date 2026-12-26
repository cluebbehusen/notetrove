import NotebookEditing
import SwiftUI

/// An open notebook.
struct EditorView: View {
    let app: AppModel
    let session: NotebookSession

    var body: some View {
        NavigationStack {
            Theme.desk
                .ignoresSafeArea()
                .navigationTitle(app.openTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button("Library", systemImage: "chevron.backward") {
                            Task { await app.close() }
                        }
                        .accessibilityIdentifier("closeNotebook")
                    }
                }
        }
        .background(Theme.desk)
        .task(id: ObjectIdentifier(session)) {
            await session.run()
        }
    }
}
