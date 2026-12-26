import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var isChoosingFolder = false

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
            Button("Choose Another Folder…") { isChoosingFolder = true }
            if !app.library.place.isDefault {
                Button("Use This iPad") { Task { await app.useDefaultLibrary() } }
            }
        } header: {
            Text("Library")
        } footer: {
            Text(
                "Notebooks are ordinary files in this folder. A folder in iCloud Drive or of another service keeps them in step with your other devices."
            )
        }
    }
}
