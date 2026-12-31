import NotebookStore
import SwiftUI

/// The notebooks of a folder, or the latest ones.
struct NotebookGrid: View {
    let app: AppModel
    let section: LibraryModel.Section
    /// Asks for the name of a folder that is added in this one.
    let addFolder: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isAddingNotebook = false
    /// Whether the library already had a folder when someone began to add a notebook.
    @State private var isInExistingLibrary = false
    @State private var renamed: NotebookReference?
    @State private var newTitle = ""
    @State private var deleted: NotebookReference?
    @State private var covered: LibraryModel.Entry?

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
                        .contextMenu { menu(for: entry) }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
        }
        .background(Theme.desk)
        .navigationTitle(title)
        .toolbar {
            // Nothing new should be outside of a library.
            if section != .loose { toolbar }
        }
        .refreshable {
            await library.refresh()
            await app.findOtherLibraries()
        }
        .onChange(of: isAddingNotebook) {
            guard isAddingNotebook else { return }
            isInExistingLibrary = library.isAdded
            library.keep()
        }
        .onChange(of: library.root) {
            // Another device has renamed or deleted the library in which the notebook should be.
            if isInExistingLibrary { isAddingNotebook = false }
        }
        .onChange(of: ObjectIdentifier(library)) {
            // What these are about is in the other place.
            isAddingNotebook = false
            (renamed, deleted, covered) = (nil, nil, nil)
        }
        .sheet(isPresented: $isAddingNotebook) {
            NewNotebookView(folder: folder, paper: app.settings.newPaper) { request in
                var request = request
                // The first libraries can have arrived in the meantime, and then it goes into the one that is shown.
                request.folder = folder
                app.settings.newPaper = request.paper
                Task { await app.create(request) }
            }
        }
        .sheet(item: $covered) { CoverSheet(app: app, entry: $0) }
        .alert("Rename Notebook", isPresented: $renamed.isPresent(), presenting: renamed) { reference in
            TextField("Name", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                // Another dialog can open before this is done.
                let title = newTitle
                perform("“\(reference.title)” could not be renamed.") { try await $0.rename(reference, to: title) }
            }
        }
        .confirmationDialog(
            "Delete “\(deleted?.title ?? "")”?",
            isPresented: $deleted.isPresent(),
            titleVisibility: .visible,
            presenting: deleted
        ) { reference in
            Button("Delete Notebook", role: .destructive) {
                perform("“\(reference.title)” could not be deleted.") { try await $0.delete(reference) }
            }
        } message: { _ in
            Text("You can get it back from Recently Deleted in the Files app for 30 days.")
        }
    }

    private var title: String {
        switch section {
        case .recents: "Recents"
        case .all: "All Notebooks"
        case .folder(let folder): FolderPath.name(of: folder)
        case .loose: "Not in a Library"
        }
    }

    /// Where a new notebook goes.
    private var folder: String {
        if case .folder(let folder) = section { folder } else { library.root }
    }

    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("Add", systemImage: "plus") {
                Button("New Notebook", systemImage: "book.closed") { isAddingNotebook = true }
                Button("New Folder", systemImage: "folder.badge.plus") { addFolder(folder) }
            } primaryAction: {
                isAddingNotebook = true
            }
            .accessibilityIdentifier("add")
        }
    }

    @ViewBuilder
    private func menu(for entry: LibraryModel.Entry) -> some View {
        let reference = entry.reference
        Button("Rename", systemImage: "pencil") {
            newTitle = reference.title
            renamed = reference
        }
        Button("Cover", systemImage: "book.closed") { covered = entry }
        Menu("Move to", systemImage: "folder") {
            ForEach([library.root] + library.folders, id: \.self) { folder in
                Button(library.label(for: folder)) {
                    perform("“\(reference.title)” could not be moved.") {
                        try await $0.move(reference, to: folder)
                    }
                }
                .disabled(folder == reference.folder)
            }
            ForEach(LibrarySwitcher.places, id: \.self) { place in
                let choices = app.libraries(in: place).filter { $0 != app.shownLibrary }
                if !choices.isEmpty {
                    Section(place?.title ?? "Other Folders") {
                        ForEach(choices, id: \.self) { choice in
                            Button(choice.name) { Task { await app.move(reference, to: choice) } }
                        }
                    }
                }
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleted = reference }
    }

    private func perform(_ title: String, _ action: @escaping (LibraryModel) async throws -> Void) {
        Task { await app.change(title, action) }
    }
}

private struct EmptyFolderView: View {
    let isWholeLibrary: Bool
    let addNotebook: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(isWholeLibrary ? "No Notebooks Yet" : "No Notebooks in This Folder", systemImage: "book.closed")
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
