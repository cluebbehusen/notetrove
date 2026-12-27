import NotebookEditing
import SwiftUI

/// Asks for the paper of a new page that isn't like the one before it.
struct NewPageView: View {
    @State var paper: PaperChoice
    let add: (PaperChoice) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { PaperForm(paper: $paper) }
                .navigationTitle("New Page")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") {
                            dismiss()
                            add(paper)
                        }
                        .disabled(!paper.size.isAllowed)
                        .accessibilityIdentifier("addOtherPage")
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
