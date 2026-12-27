import NotebookEditing
import SwiftUI

/// What someone wants a new notebook to be like.
struct NewNotebook {
    var title = ""
    var folder: String
    var paper: PaperChoice
}

struct NewNotebookView: View {
    @State private var request: NewNotebook
    let create: (NewNotebook) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool

    init(folder: String, paper: PaperChoice, create: @escaping (NewNotebook) -> Void) {
        _request = State(initialValue: NewNotebook(folder: folder, paper: paper))
        self.create = create
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $request.title)
                    .font(Theme.title(.title3))
                    .focused($isTitleFocused)
                    .submitLabel(.done)
                    .onSubmit(finish)
                    .accessibilityIdentifier("notebookName")
                PaperForm(paper: $request.paper)
            }
            .navigationTitle("New Notebook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: finish)
                        .disabled(!request.paper.size.isAllowed)
                        .accessibilityIdentifier("createNotebook")
                }
            }
            .onAppear { isTitleFocused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func finish() {
        guard request.paper.size.isAllowed else { return }
        dismiss()
        create(request)
    }
}
