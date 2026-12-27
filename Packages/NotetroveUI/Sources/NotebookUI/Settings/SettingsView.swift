import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var isChoosingFolder = false
    @State private var isAskingToMove = false
    /// `nil` if they can't be counted.
    @State private var notebooksOnDevice: Int? = 0

    var body: some View {
        @Bindable var settings = app.settings
        @Bindable var tools = app.tools
        NavigationStack {
            Form {
                // The library can't be changed while one of its notebooks is open.
                if app.session == nil { library }
                Section("Tools") {
                    Stepper("Pens: \(tools.presetCount)", value: $tools.presetCount, in: ToolModel.presetCounts)
                    Picker("Position", selection: $settings.railEdge) {
                        Text("Left").tag(RailEdge.left)
                        Text("Right").tag(RailEdge.right)
                        Text("Bottom").tag(RailEdge.bottom)
                    }
                }
                Section("Apple Pencil") {
                    Picker("Palette", selection: $settings.palette) {
                        Text("Arc").tag(PaletteLayout.Shape.arc)
                        Text("Box").tag(PaletteLayout.Shape.box)
                    }
                }
                Section {
                    Picker("Paper", selection: $settings.paper) {
                        Text("Match System").tag(AppSettings.Paper.matchSystem)
                        Text("Always Light").tag(AppSettings.Paper.alwaysLight)
                    }
                }
                Section {
                    Toggle("Draw with a Finger", isOn: $settings.drawsWithFinger)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .confirm) { dismiss() }
                        .tint(Theme.filledAccent)
                }
            }
            .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let url): Task { await app.moveLibrary(to: url) }
                case .failure(let error):
                    app.failure = AppModel.Failure(
                        title: "This folder cannot be used.",
                        message: Wording.explanation(of: error)
                    )
                }
            }
        }
    }

    private var library: some View {
        Section("Library") {
            LabeledContent("Location", value: app.library.placeName)
            if app.library.place.kind != .cloud, app.folder.cloud.isAvailable {
                Button("Use iCloud Drive") {
                    if notebooksOnDevice == 0 { useCloud(movingNotebooks: false) } else { isAskingToMove = true }
                }
            }
            if app.library.place.kind == .cloud, notebooksOnDevice != 0 {
                Button("Move \(notebookCount) from This iPad") { useCloud(movingNotebooks: true) }
            }
            if app.library.place.kind != .device {
                Button("Use This iPad") { Task { await app.useDevice() } }
            }
            Button("Choose Another Folder…") { isChoosingFolder = true }
        }
        .task(id: app.library.place.url) { notebooksOnDevice = await app.folder.notebooksOnDevice() }
        .confirmationDialog(
            "Move \(notebookCount) to iCloud Drive?",
            isPresented: $isAskingToMove,
            titleVisibility: .visible
        ) {
            Button("Move to iCloud Drive") { useCloud(movingNotebooks: true) }
            Button("Leave on This iPad") { useCloud(movingNotebooks: false) }
        } message: {
            Text("Notebooks that you leave on this iPad will be hidden.")
        }
    }

    private var notebookCount: String {
        switch notebooksOnDevice {
        case nil: "Notebooks"
        case 1?: "1 Notebook"
        case let count?: "\(count) Notebooks"
        }
    }

    /// The settings close, because moving covers the whole app.
    private func useCloud(movingNotebooks: Bool) {
        dismiss()
        Task { await app.useCloud(movingNotebooks: movingNotebooks) }
    }
}
