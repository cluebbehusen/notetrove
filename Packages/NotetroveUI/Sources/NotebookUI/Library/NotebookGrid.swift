import NotebookStore
import SwiftUI

/// The notebooks of a folder, or the latest ones.
struct NotebookGrid: View {
    let app: AppModel
    let section: LibraryModel.Section
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isAddingNotebook = false
    @State private var isAddingFolder = false
    @State private var newFolder = ""
    @State private var renamed: NotebookReference?
    @State private var newTitle = ""
    @State private var deleted: NotebookReference?

    private var library: LibraryModel { app.library }
    private var entries: [LibraryModel.Entry] { library.entries(in: section) }
    /// Large text needs wider cards, or titles would have two letters in each line.
    private var cardWidth: GridItem.Size {
        typeSize.isAccessibilitySize ? .adaptive(minimum: 290, maximum: 400) : .adaptive(minimum: 150, maximum: 210)
    }

    var body: some View {
        ScrollView {
            if entries.isEmpty, library.isLoaded {
                EmptyFolderView(isWholeLibrary: library.entries.isEmpty) { isAddingNotebook = true }
                    .containerRelativeFrame(.vertical) { height, _ in height * 0.8 }
            } else {
                LazyVGrid(
                    columns: [GridItem(cardWidth, spacing: 28, alignment: .top)],
                    spacing: 32
                ) {
                    ForEach(entries) { entry in
                        NotebookCard(entry: entry, library: library, settings: app.settings) {
                            Task { await app.open(entry.reference) }
                        }
                        .contextMenu { menu(for: entry.reference) }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
        }
        .background(Theme.desk)
        .navigationTitle(title)
        .toolbar { toolbar }
        .refreshable { await library.refresh() }
        .sheet(isPresented: $isAddingNotebook) {
            NewNotebookView(folder: folder, paper: app.settings.newPaper) { request in
                app.settings.newPaper = request.paper
                Task { await app.create(request) }
            }
        }
        .alert("New Folder", isPresented: $isAddingFolder) {
            TextField("Name", text: $newFolder)
            Button("Cancel", role: .cancel) {}
            Button("Add") { perform("The folder can’t be added.") { try await library.addFolder(newFolder) } }
        }
        .alert("Rename Notebook", isPresented: $renamed.isPresent(), presenting: renamed) { reference in
            TextField("Name", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                perform("“\(reference.title)” can’t be renamed.") { try await library.rename(reference, to: newTitle) }
            }
        }
        .confirmationDialog(
            "Delete “\(deleted?.title ?? "")”?",
            isPresented: $deleted.isPresent(),
            titleVisibility: .visible,
            presenting: deleted
        ) { reference in
            Button("Delete Notebook", role: .destructive) {
                perform("“\(reference.title)” can’t be deleted.") { try await library.delete(reference) }
            }
        } message: { _ in
            Text("You can get it back from Recently Deleted in the Files app for 30 days.")
        }
    }

    private var title: String {
        switch section {
        case .recents: "Recents"
        case .folder(""): library.placeName
        case .folder(let folder): folder.split(separator: "/").last.map(String.init) ?? folder
        }
    }

    /// Where a new notebook goes.
    private var folder: String {
        if case .folder(let folder) = section { folder } else { "" }
    }

    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("Add", systemImage: "plus") {
                Button("New Notebook", systemImage: "book.closed") { isAddingNotebook = true }
                Button("New Folder", systemImage: "folder.badge.plus") {
                    newFolder = ""
                    isAddingFolder = true
                }
            } primaryAction: {
                isAddingNotebook = true
            }
            .accessibilityIdentifier("add")
        }
    }

    @ViewBuilder
    private func menu(for reference: NotebookReference) -> some View {
        Button("Rename", systemImage: "pencil") {
            newTitle = reference.title
            renamed = reference
        }
        Menu("Move to", systemImage: "folder") {
            ForEach([""] + library.folders, id: \.self) { folder in
                Button(folder.isEmpty ? library.placeName : folder) {
                    perform("“\(reference.title)” can’t be moved.") { try await library.move(reference, to: folder) }
                }
                .disabled(folder == reference.folder)
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleted = reference }
    }

    private func perform(_ title: String, _ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                app.failure = AppModel.Failure(title: title, message: Wording.explanation(of: error))
            }
        }
    }
}

private struct EmptyFolderView: View {
    let isWholeLibrary: Bool
    let addNotebook: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(isWholeLibrary ? "No Notebooks Yet" : "No Notebooks in This Folder", systemImage: "book.closed")
        } description: {
            Text(isWholeLibrary ? "Notebooks are ordinary files. You will also find them in the Files app." : "")
        } actions: {
            Button("New Notebook", action: addNotebook)
                .buttonStyle(.borderedProminent)
                .tint(Theme.filledAccent)
                .accessibilityIdentifier("newNotebook")
        }
    }
}

extension Binding {
    /// Whether there is a value. Setting it to `false` removes the value.
    func isPresent<Wrapped>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool>(get: { wrappedValue != nil }, set: { if !$0 { wrappedValue = nil } })
    }
}
