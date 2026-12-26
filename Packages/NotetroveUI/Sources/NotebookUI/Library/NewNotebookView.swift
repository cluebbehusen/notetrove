import NotebookEditing
import NotebookFormat
import NotebookRender
import SwiftUI

/// What someone wants a new notebook to be like.
struct NewNotebook {
    var title = ""
    var folder: String
    var pattern = Background.Pattern.Kind.ruled
    var size = PaperSize.usual(in: .current)
}

struct NewNotebookView: View {
    @State private var request: NewNotebook
    let create: (NewNotebook) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool

    init(folder: String, create: @escaping (NewNotebook) -> Void) {
        _request = State(initialValue: NewNotebook(folder: folder))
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
                Section("Paper") {
                    ScrollView(.horizontal) {
                        HStack(spacing: 18) {
                            ForEach([Background.Pattern.Kind.ruled, .grid, .dots, .blank], id: \.self) { pattern in
                                PaperChoice(
                                    pattern: pattern,
                                    size: request.size,
                                    isSelected: request.pattern == pattern
                                ) {
                                    request.pattern = pattern
                                }
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .scrollIndicators(.hidden)
                    Picker("Size", selection: $request.size) {
                        Text("Letter").tag(PaperSize.letter)
                        Text("A4").tag(PaperSize.a4)
                    }
                }
            }
            .navigationTitle("New Notebook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: finish)
                        .accessibilityIdentifier("createNotebook")
                }
            }
            .onAppear { isTitleFocused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func finish() {
        dismiss()
        create(request)
    }
}

private struct PaperChoice: View {
    let pattern: Background.Pattern.Kind
    let size: PaperSize
    let isSelected: Bool
    let select: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: CGImage?

    var body: some View {
        Button(action: select) {
            VStack(spacing: 6) {
                ZStack {
                    Theme.paper
                    if let image { Image(decorative: image, scale: 1).resizable() }
                }
                .frame(width: 84, height: 84 * size.height / size.width)
                .clipShape(.rect(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isSelected ? Theme.accent : .gray.opacity(0.35), lineWidth: isSelected ? 3 : 1)
                }
                Text(name)
                    .font(.footnote.weight(isSelected ? .semibold : .regular))
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: Request(size: size, isDark: colorScheme == .dark)) {
            image = await Self.draw(pattern, size, isDark: colorScheme == .dark)
        }
    }

    private struct Request: Hashable {
        let size: PaperSize
        let isDark: Bool
    }

    private var name: LocalizedStringKey {
        switch pattern {
        case .blank: "Blank"
        case .ruled: "Ruled"
        case .grid: "Grid"
        case .dots: "Dots"
        }
    }

    @InkRendering
    private static func draw(_ pattern: Background.Pattern.Kind, _ size: PaperSize, isDark: Bool) -> CGImage? {
        let notebook = Notebook.new(size: size, pattern: pattern, by: DeviceID(value: 1))
        guard let page = notebook.pages.values.first else { return nil }
        // Only the upper part, at a scale at which the lines can still be told apart.
        let part = CGRect(x: 0, y: 0, width: size.width / 2, height: size.height / 2)
        return PagePicture(page.contents).image(of: part, scale: 1, isDark: isDark)
    }
}
