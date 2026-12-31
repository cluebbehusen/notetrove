import SwiftUI

struct SettingsView: View {
    let app: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = app.settings
        @Bindable var tools = app.tools
        NavigationStack {
            Form {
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
                    Toggle("Hold to Make Shapes", isOn: $settings.holdsToMakeShapes)
                }
                Section {
                    Picker("Paper", selection: $settings.paper) {
                        Text("Match System").tag(AppSettings.Paper.matchSystem)
                        Text("Always Light").tag(AppSettings.Paper.alwaysLight)
                    }
                }
                Section {
                    Toggle("Snap to Other Shapes", isOn: $settings.snapsToShapes)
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
        }
    }
}
