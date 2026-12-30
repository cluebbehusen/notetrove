import SwiftUI

/// What someone wants to do with a library or a folder and has to name or confirm first.
enum LibraryRequest: Hashable {
    case addLibrary
    case addFolder(parent: String)
    /// A library is a folder, too.
    case rename(String)
    case deleteFolder(String)

    /// The folder it is about.
    var folder: String {
        switch self {
        case .addLibrary: ""
        case .addFolder(let folder), .rename(let folder), .deleteFolder(let folder): folder
        }
    }

    var isAddingLibrary: Bool { self == .addLibrary }
    var isAddingFolder: Bool { if case .addFolder = self { true } else { false } }
    var isRenaming: Bool { if case .rename = self { true } else { false } }
    var isDeleting: Bool { if case .deleteFolder = self { true } else { false } }
}

/// The menu for a folder in the sidebar.
struct FolderMenu: View {
    let app: AppModel
    let folder: String
    @Binding var request: LibraryRequest?

    var body: some View {
        Button("New Folder", systemImage: "folder.badge.plus") { request = .addFolder(parent: folder) }
        Button("Rename", systemImage: "pencil") { request = .rename(folder) }
        Menu("Move to", systemImage: "folder") {
            ForEach(app.library.targets(for: folder), id: \.self) { target in
                Button(app.library.label(for: target)) { Task { await app.moveFolder(folder, to: target) } }
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { request = .deleteFolder(folder) }
    }
}

extension View {
    /// Asks for a name, or whether to delete a folder.
    func libraryAlerts(_ request: Binding<LibraryRequest?>, in app: AppModel) -> some View {
        modifier(LibraryAlerts(app: app, request: request))
    }
}

private struct LibraryAlerts: ViewModifier {
    let app: AppModel
    @Binding var request: LibraryRequest?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: request) {
                // Not when a dialog closes, because its button may still need the name.
                guard let request else { return }
                name = request.isRenaming ? FolderPath.name(of: request.folder) : ""
            }
            .alert("New Library", isPresented: isPresented(\.isAddingLibrary)) {
                TextField("Name", text: $name)
                let places = app.placesForLibraries
                ForEach(places, id: \.self) { place in
                    Button(places.count == 1 ? "Add" : "Add to \(place.title)") { addLibrary(in: place) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("New Folder", isPresented: isPresented(\.isAddingFolder), presenting: request) { request in
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Add") { addFolder(in: request.folder) }
            }
            .alert(
                request?.folder == app.library.root ? "Rename Library" : "Rename Folder",
                isPresented: isPresented(\.isRenaming),
                presenting: request
            ) { request in
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Rename") { rename(request.folder) }
            }
            .confirmationDialog(
                "Delete “\(request.map(\.folder).map(FolderPath.name) ?? "")”?",
                isPresented: isPresented(\.isDeleting),
                titleVisibility: .visible,
                presenting: request
            ) { request in
                Button("Delete Folder", role: .destructive) { Task { await app.deleteFolder(request.folder) } }
            } message: { request in
                let count = app.library.notebookCount(in: request.folder)
                if count > 0 { Text(warning(count)) }
            }
    }

    private func warning(_ count: Int) -> String {
        count == 1
            ? "It contains 1 notebook. You can get it back from Recently Deleted in the Files app for 30 days."
            : "It contains \(count) notebooks. You can get them back from Recently Deleted in the Files app for 30 days."
    }

    private func isPresented(_ isKind: @escaping (LibraryRequest) -> Bool) -> Binding<Bool> {
        Binding(get: { request.map(isKind) ?? false }, set: { if !$0 { request = nil } })
    }

    // The dialog is over by the time a task runs, so the name is read before.

    private func addLibrary(in place: LibraryFolder.Kind) {
        let name = name
        Task { await app.addLibrary(name, in: place) }
    }

    private func addFolder(in parent: String) {
        let name = name
        Task { await app.addFolder(name, in: parent) }
    }

    private func rename(_ folder: String) {
        let name = name
        Task { await app.renameFolder(folder, to: name) }
    }
}
