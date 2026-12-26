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
                Section {
                    Picker("Palette", selection: $settings.palette) {
                        Text("Arc").tag(PaletteLayout.Shape.arc)
                        Text("Box").tag(PaletteLayout.Shape.box)
                    }
                } header: {
                    Text("Apple Pencil")
                } footer: {
                    Text(
                        "A squeeze of Apple Pencil Pro opens the palette at its tip. What squeeze and double-tap do is chosen in the iPad’s settings under Apple Pencil."
                    )
                }
                Section {
                    Picker("Paper", selection: $settings.paper) {
                        Text("Match System").tag(AppSettings.Paper.matchSystem)
                        Text("Always Light").tag(AppSettings.Paper.alwaysLight)
                    }
                } footer: {
                    Text("Colors are always stored for light paper, and exported that way.")
                }
                Section {
                    Toggle("Draw with a Finger", isOn: $settings.drawsWithFinger)
                } footer: {
                    Text("When this is off, only Apple Pencil writes, and fingers scroll.")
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
                        title: "This folder can’t be used.",
                        message: Wording.explanation(of: error)
                    )
                }
            }
        }
    }

    private var library: some View {
        Section {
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
        } header: {
            Text("Library")
        } footer: {
            Text(explanation)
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
            Text("The app shows one place at a time. Notebooks that you leave stay on this iPad.")
        }
    }

    private var notebookCount: String {
        switch notebooksOnDevice {
        case nil: "Notebooks"
        case 1?: "1 Notebook"
        case let count?: "\(count) Notebooks"
        }
    }

    private var explanation: String {
        switch app.library.place.kind {
        case .cloud: "Your notebooks are ordinary files in the folder Notetrove in iCloud Drive."
        case .device where !app.folder.cloud.isAvailable:
            "Your notebooks are ordinary files on this iPad. To keep them in iCloud Drive, turn it on for Notetrove in the iPad’s settings."
        case .device:
            "Your notebooks are ordinary files on this iPad. In iCloud Drive, your other devices have them too."
        case .chosen: "Your notebooks are ordinary files in this folder."
        }
    }

    /// The settings close, because moving covers the whole app.
    private func useCloud(movingNotebooks: Bool) {
        dismiss()
        Task { await app.useCloud(movingNotebooks: movingNotebooks) }
    }
}
