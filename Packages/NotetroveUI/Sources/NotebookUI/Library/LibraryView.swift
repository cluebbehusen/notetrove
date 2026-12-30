import NotebookStore
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    let app: AppModel
    @State private var isShowingSettings = false
    @State private var isOpeningFolder = false
    @State private var request: LibraryRequest?
    @State private var columns = NavigationSplitViewVisibility.automatic

    private var library: LibraryModel { app.library }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
                .navigationTitle("Notetrove")
                .navigationBarTitleDisplayMode(.inline)
        } detail: {
            NotebookGrid(app: app, section: library.section ?? .recents) { request = .addFolder(parent: $0) }
        }
        .navigationSplitViewStyle(.balanced)
        .onGeometryChange(for: Bool.self) {
            $0.size.width < Self.narrowWidth
        } action: { isNarrow in
            columns = isNarrow ? .detailOnly : .all
        }
        .libraryAlerts($request, in: app)
        .sheet(isPresented: $isShowingSettings) {
            SettingsView(app: app)
        }
        .fileImporter(isPresented: $isOpeningFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): Task { await app.openFolder(url) }
            case .failure(let error):
                app.failure = AppModel.Failure(
                    title: "This folder cannot be used.",
                    message: Wording.explanation(of: error)
                )
            }
        }
        .onChange(of: request) { if request != nil { library.keep() } }
        .onChange(of: library.section) {
            switch library.section {
            case .all, .folder: library.keep()
            // These can also be shown without anyone having asked for them.
            case .recents, .loose, nil: break
            }
        }
        .onChange(of: app.shownLibrary) {
            // The other library can have a folder with the same name.
            request = nil
        }
        .task(id: ObjectIdentifier(library)) {
            await library.watch()
        }
        .task {
            do {
                // Nobody reports what other devices change in a place that isn't shown.
                while true {
                    if app.session == nil { await app.findOtherLibraries() }
                    try await Task.sleep(for: .seconds(20))
                }
            } catch {
                // The view is gone.
            }
        }
    }

    /// Below this width, the sidebar leaves too little room for the notebooks. An iPad mini in portrait is narrower.
    private nonisolated static let narrowWidth: CGFloat = 800

    private var sidebar: some View {
        @Bindable var library = library
        return List(selection: $library.section) {
            Label("Recents", systemImage: "clock")
                .tag(LibraryModel.Section.recents)
            Label("All Notebooks", systemImage: "books.vertical")
                .badge(library.entries.count)
                .tag(LibraryModel.Section.all)
            if !library.folders.isEmpty {
                Section("Folders") {
                    ForEach(library.folders, id: \.self, content: row)
                }
            }
            let loose = library.entries(in: .loose).count
            if loose > 0 {
                Section {
                    Label("Not in a Library", systemImage: "tray")
                        .badge(loose)
                        .tag(LibraryModel.Section.loose)
                }
            }
        }
        .tint(Theme.filledAccent)
        .safeAreaBar(edge: .bottom) { bar }
    }

    private func row(for folder: String) -> some View {
        Label(FolderPath.name(of: folder), systemImage: "folder")
            .badge(library.entries(in: .folder(folder)).count)
            .padding(.leading, CGFloat(FolderPath.depth(of: library.label(for: folder)) - 1) * 16)
            .tag(LibraryModel.Section.folder(folder))
            .contextMenu { FolderMenu(app: app, folder: folder, request: $request) }
    }

    private var bar: some View {
        HStack {
            LibrarySwitcher(app: app, request: $request) { isOpeningFolder = true }
            Spacer()
            button("Getting Started", "questionmark.circle") { app.isShowingTutorial = true }
                .accessibilityIdentifier("tutorial")
            button("Settings", "gearshape") { isShowingSettings = true }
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
}
