import NotebookFormat
import NotebookRender
import SwiftUI

/// The settings of the tool that was tapped twice.
struct ToolSettings: View {
    let tools: ToolModel
    let tool: Tool

    var body: some View {
        switch tool {
        case .pen(let id):
            if let index = tools.presets.firstIndex(where: { $0.id == id }) {
                PenSettings(preset: Bindable(tools).presets[index])
            }
        case .eraser: EraserSettings(tools: tools)
        case .lasso: EmptyView()
        }
    }
}

/// Shows the result large, and then ink, width, and color. There are no sliders for opacity or smoothing.
private struct PenSettings: View {
    @Binding var preset: Preset
    @Environment(\.colorScheme) private var colorScheme

    private static let colors: [UInt32] = [
        0x1C22_30FF, 0x6B72_80FF, 0x2C62_B8FF, 0x0E7C_86FF, 0x2E7D_32FF, 0xC23B_2CFF, 0xC2570CFF, 0x7E3F_B0FF,
    ]
    private static let highlightColors: [UInt32] = [0xFFD5_4AFF, 0x9BE3_7BFF, 0x7CC9_F5FF, 0xF7A1_C4FF]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PresetSymbol(preset: preset, isDark: colorScheme == .dark)
                .scaleEffect(4)
                .frame(maxWidth: .infinity, minHeight: 76)
                .background(Theme.paper, in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            Picker("Ink", selection: $preset.ink) {
                ForEach([Ink.pen, .fountain, .pencil, .marker], id: \.rawValue) { ink in
                    Text(PenNames.name(of: ink)).tag(ink.rawValue)
                }
            }
            .pickerStyle(.segmented)
            LabeledContent("Width") {
                Slider(value: $preset.width, in: widths)
                    .frame(maxWidth: 220)
                    .accessibilityValue("\(preset.width.formatted(.number.precision(.fractionLength(1)))) points")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44)), count: 5), spacing: 8) {
                ForEach(preset.isHighlighter ? Self.highlightColors : Self.colors, id: \.self) { color in
                    ColorButton(color: color, isSelected: preset.color == color, isDark: colorScheme == .dark) {
                        preset.color = color
                    }
                }
                ColorPicker("Other Color", selection: customColor, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 44, height: 44)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(20)
        .frame(width: 320)
        .onChange(of: preset.ink) { _, ink in
            // A pen as wide as a marker is of no use, and the other way around.
            preset.width = min(max(preset.width, widths.lowerBound), widths.upperBound)
            if ink == Ink.marker.rawValue, !Self.highlightColors.contains(preset.color) {
                preset.color = Self.highlightColors[0]
            }
        }
    }

    private var widths: ClosedRange<Double> {
        preset.isHighlighter ? 8...28 : 1...8
    }

    private var customColor: Binding<Color> {
        Binding(
            get: { Color(uiColor: PageColor(rgba: preset.color).platformColor) },
            set: { preset.color = PageColor(UIColor($0)).rgba }
        )
    }
}

struct ColorButton: View {
    let color: UInt32
    let isSelected: Bool
    let isDark: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            Circle()
                .fill(PresetSymbol.color(color, isDark: isDark))
                .frame(width: 26, height: 26)
                .padding(5)
                .overlay {
                    if isSelected { Circle().strokeBorder(Theme.accent, lineWidth: 2) }
                }
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PenNames.name(ofColor: color))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct EraserSettings: View {
    let tools: ToolModel

    var body: some View {
        @Bindable var tools = tools
        Picker("Erase", selection: $tools.eraser) {
            Text("Whole Strokes").tag(ToolModel.Eraser.wholeStrokes)
            Text("Only What It Touches").tag(ToolModel.Eraser.partial)
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .padding()
        .frame(width: 280)
    }
}

/// Names for VoiceOver and for the pickers.
enum PenNames {
    private static let colors: [UInt32: String] = [
        0x1C22_30FF: "Black", 0x6B72_80FF: "Gray", 0x2C62_B8FF: "Blue", 0x0E7C_86FF: "Teal", 0x2E7D_32FF: "Green",
        0xC23B_2CFF: "Red", 0xC257_0CFF: "Orange", 0x7E3F_B0FF: "Purple", 0xFFD5_4AFF: "Yellow",
        0x9BE3_7BFF: "Light green",
        0x7CC9_F5FF: "Light blue", 0xF7A1_C4FF: "Pink", 0xFFB3_6BFF: "Light orange",
    ]

    static func name(of ink: Ink) -> String {
        switch ink {
        case .pen: "Pen"
        case .monoline: "Monoline"
        case .fountain: "Fountain"
        case .reed: "Reed"
        case .marker: "Marker"
        case .pencil: "Pencil"
        case .crayon: "Crayon"
        case .watercolor: "Watercolor"
        }
    }

    static func name(ofColor color: UInt32) -> String {
        colors[color] ?? "Custom color"
    }

    static func name(of preset: Preset) -> String {
        "\(name(ofColor: preset.color)) \(name(of: preset.inkType).lowercased())"
    }
}
