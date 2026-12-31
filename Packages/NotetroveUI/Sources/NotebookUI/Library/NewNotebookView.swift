import NotebookEditing
import SwiftUI

/// What someone wants a new notebook to be like.
struct NewNotebook {
    var title = ""
    var folder: String
    var paper: PaperChoice
    /// `nil` stands for the first page.
    var cover: String?
}

struct NewNotebookView: View {
    @State private var request: NewNotebook
    @State private var isChoosingCover = false
    let create: (NewNotebook) -> Void
    @Environment(\.dismiss) private var dismiss

    init(folder: String, paper: PaperChoice, create: @escaping (NewNotebook) -> Void) {
        _request = State(initialValue: NewNotebook(folder: folder, paper: paper))
        self.create = create
    }

    var body: some View {
        NavigationStack {
            Form {
                HStack(spacing: 20) {
                    Button {
                        isChoosingCover = true
                    } label: {
                        cover
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cover")
                    .accessibilityValue(CoverCatalog.design(request.cover)?.name ?? "First Page")
                    .accessibilityIdentifier("cover")
                    TextField("Name", text: $request.title)
                        .font(Theme.title(.title3))
                        .submitLabel(.done)
                        .onSubmit(finish)
                        .accessibilityIdentifier("notebookName")
                }
                .padding(.vertical, 6)
                PaperForm(paper: $request.paper)
            }
            .navigationTitle("New Notebook")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $isChoosingCover) {
                CoverGallery(title: request.title, selected: request.cover) { cover in
                    request.cover = cover
                    isChoosingCover = false
                } firstPage: {
                    firstPage
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: finish)
                        .accessibilityIdentifier("createNotebook")
                }
            }
        }
    }

    private var cover: some View {
        Group {
            if let design = CoverCatalog.design(request.cover) {
                CoverView(design: design, title: request.title, size: .small)
            } else {
                firstPage
            }
        }
        .frame(width: 84, height: 112)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "pencil.circle.fill")
                .font(.title2)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Theme.filledAccent)
                .offset(x: 8, y: 8)
        }
    }

    private var firstPage: some View {
        EmptyPageView(pattern: request.paper.pattern, size: request.paper.size)
            .clipShape(.rect(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.gray.opacity(0.35), lineWidth: 1) }
    }

    private func finish() {
        dismiss()
        create(request)
    }
}
