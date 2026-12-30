import SwiftUI

/// What someone wants to do with a folder and has to confirm or name first.
enum FolderRequest: Hashable {
    case add(parent: String)
    case rename(String)
    case delete(String)

    /// The folder it is about.
    var folder: String {
        switch self {
        case .add(let folder), .rename(let folder), .delete(let folder): folder
        }
    }

    var isAdding: Bool { if case .add = self { true } else { false } }
    var isRenaming: Bool { if case .rename = self { true } else { false } }
    var isDeleting: Bool { if case .delete = self { true } else { false } }
}

/// The menu for a folder in the sidebar.
struct FolderMenu: View {
    let app: AppModel
    let folder: String
    @Binding var section: LibraryModel.Section?
    @Binding var request: FolderRequest?

    private var name: String { FolderPath.name(of: folder) }

    var body: some View {
        Button("New Folder", systemImage: "folder.badge.plus") { request = .add(parent: folder) }
        Button("Rename", systemImage: "pencil") { request = .rename(folder) }
        Menu("Move to", systemImage: "folder") {
            ForEach(app.library.targets(for: folder), id: \.self) { target in
                Button(target.isEmpty ? app.library.placeName : target) { move(to: target) }
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) {
            request = .delete(folder)
        }
    }

    private func move(to target: String) {
        Task { section.follow(folder, to: await app.moveFolder(folder, to: target)) }
    }
}

extension View {
    /// Asks for the name of a folder, or whether to delete it.
    func folderAlerts(
        _ request: Binding<FolderRequest?>,
        in app: AppModel,
        section: Binding<LibraryModel.Section?>
    ) -> some View {
        modifier(FolderAlerts(app: app, request: request, section: section))
    }
}

private struct FolderAlerts: ViewModifier {
    let app: AppModel
    @Binding var request: FolderRequest?
    @Binding var section: LibraryModel.Section?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: request) {
                // Not when a dialog closes, because its button may still need the name.
                guard let request else { return }
                name = request.isRenaming ? FolderPath.name(of: request.folder) : ""
            }
            .alert("New Folder", isPresented: isPresented(\.isAdding), presenting: request) { request in
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Add") { add(request) }
            }
            .alert("Rename Folder", isPresented: isPresented(\.isRenaming), presenting: request) { request in
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Rename") { rename(request) }
            }
            .confirmationDialog(
                "Delete “\(request.map(\.folder).map(FolderPath.name) ?? "")”?",
                isPresented: isPresented(\.isDeleting),
                titleVisibility: .visible,
                presenting: request
            ) { request in
                Button("Delete Folder", role: .destructive) {
                    Task { await $section.delete(request.folder, in: app) }
                }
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

    private func isPresented(_ isKind: @escaping (FolderRequest) -> Bool) -> Binding<Bool> {
        Binding(get: { request.map(isKind) ?? false }, set: { if !$0 { request = nil } })
    }

    // The buttons get the request from the dialog, because it is over by the time they run. The name is read then.

    private func add(_ request: FolderRequest) {
        let name = name
        Task {
            if let new = await app.addFolder(name, in: request.folder) { section = .folder(new) }
        }
    }

    private func rename(_ request: FolderRequest) {
        let name = name
        Task { section.follow(request.folder, to: await app.renameFolder(request.folder, to: name)) }
    }
}

extension LibraryModel.Section? {
    /// Stays in a folder, or in one of the folders in it, when its path changes.
    mutating func follow(_ old: String, to new: String?) {
        guard let new, case .folder(let folder) = self, FolderPath.isSame(folder, orInside: old) else { return }
        self = .folder(new + folder.dropFirst(old.count))
    }

    fileprivate mutating func leave(_ deleted: String) {
        guard case .folder(let folder) = self, FolderPath.isSame(folder, orInside: deleted) else { return }
        self = .folder(FolderPath.parent(of: deleted))
    }
}

extension Binding where Value == LibraryModel.Section? {
    /// Deletes a folder, and shows the one around it if it was shown.
    fileprivate func delete(_ folder: String, in app: AppModel) async {
        if await app.deleteFolder(folder) { wrappedValue.leave(folder) }
    }
}
