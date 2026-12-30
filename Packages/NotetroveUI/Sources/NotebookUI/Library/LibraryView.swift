import NotebookStore
import SwiftUI

struct LibraryView: View {
    let app: AppModel
    @State private var section: LibraryModel.Section? = .recents
    @State private var isShowingSettings = false
    @State private var folderRequest: FolderRequest?
    @State private var columns = NavigationSplitViewVisibility.automatic

    private var library: LibraryModel { app.library }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
                .navigationTitle("Notetrove")
                .navigationBarTitleDisplayMode(.inline)
        } detail: {
            NotebookGrid(app: app, section: section ?? .recents) { folderRequest = .add(parent: $0) }
        }
        .navigationSplitViewStyle(.balanced)
        .onGeometryChange(for: Bool.self) {
            $0.size.width < Self.narrowWidth
        } action: { isNarrow in
            columns = isNarrow ? .detailOnly : .all
        }
        .folderAlerts($folderRequest, in: app, section: $section)
        .sheet(isPresented: $isShowingSettings) {
            SettingsView(app: app)
        }
        .onChange(of: ObjectIdentifier(library)) {
            // The other library can have a folder with the same name.
            section = .recents
            folderRequest = nil
        }
        .task(id: ObjectIdentifier(library)) {
            await library.watch()
        }
    }

    /// Below this width, the sidebar leaves too little room for the notebooks. An iPad mini in portrait is narrower.
    private nonisolated static let narrowWidth: CGFloat = 800

    private var sidebar: some View {
        List(selection: $section) {
            Label("Recents", systemImage: "clock")
                .tag(LibraryModel.Section.recents)
            Section("Library") {
                Label(library.placeName, systemImage: "books.vertical")
                    .badge(library.entries(in: .folder("")).count)
                    .tag(LibraryModel.Section.folder(""))
                ForEach(library.folders, id: \.self) { folder in
                    Label(FolderPath.name(of: folder), systemImage: "folder")
                        .badge(library.entries(in: .folder(folder)).count)
                        .padding(.leading, CGFloat(FolderPath.depth(of: folder) - 1) * 16)
                        .tag(LibraryModel.Section.folder(folder))
                        .contextMenu {
                            FolderMenu(app: app, folder: folder, section: $section, request: $folderRequest)
                        }
                }
            }
        }
        .tint(Theme.filledAccent)
        .safeAreaBar(edge: .bottom) {
            LibraryStatus(
                library: library,
                showTutorial: { app.isShowingTutorial = true },
                showSettings: { isShowingSettings = true }
            )
        }
    }
}

/// Where the library is, and whether everything has reached it.
private struct LibraryStatus: View {
    let library: LibraryModel
    let showTutorial: () -> Void
    let showSettings: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(library.placeName)
                    .font(.footnote.weight(.semibold))
                Text(status)
                    .font(.caption)
                    .foregroundStyle(library.failure == nil ? Theme.quietText : Theme.margin)
            }
            Spacer()
            button("Getting Started", "questionmark.circle", action: showTutorial)
                .accessibilityIdentifier("tutorial")
            button("Settings", "gearshape", action: showSettings)
                .accessibilityIdentifier("settings")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func button(_ name: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(name, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
    }

    private var status: String {
        if let failure = library.failure { return failure }
        let count = library.unsent.count
        return count == 0 ? "Up to date" : "\(count) waiting to be sent"
    }
}
