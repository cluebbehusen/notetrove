import NotebookFormat
import NotebookRender
import PencilKit
import SwiftUI

/// The tools beside the page. The rail has a gutter of its own and never covers writing.
struct ToolRail: View {
    static let gutter: CGFloat = 60

    let tools: ToolModel
    let isDark: Bool
    @State private var openSettings: Tool?

    var body: some View {
        VStack(spacing: 2) {
            ForEach(tools.presets) { preset in
                button(for: .pen(preset.id)) {
                    PresetSymbol(preset: preset, isDark: isDark)
                }
                .accessibilityLabel(PenNames.name(of: preset))
            }
            Divider()
                .frame(width: 24)
                .padding(.vertical, 6)
            button(for: .eraser) { Image(systemName: "eraser") }
                .accessibilityLabel("Eraser")
                .accessibilityIdentifier("eraser")
            button(for: .lasso) { Image(systemName: "lasso") }
                .accessibilityLabel("Lasso")
                .accessibilityIdentifier("lasso")
        }
        .font(.system(size: 19))
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
        .glassEffect(.regular, in: .capsule)
    }

    /// A first tap chooses the tool, and a second one opens its settings.
    private func button(for tool: Tool, @ViewBuilder symbol: () -> some View) -> some View {
        let isActive = tools.tool == tool
        return Button {
            if isActive, tool != .lasso {
                openSettings = tool
            } else {
                tools.tool = tool
            }
        } label: {
            symbol()
                .frame(width: 44, height: 44)
                .background {
                    if isActive {
                        Circle()
                            .fill(Theme.accent.opacity(0.16))
                            .strokeBorder(Theme.accent, lineWidth: 1.5)
                            .padding(3)
                    }
                }
                .overlay(alignment: .trailing) {
                    if isActive, tool != .lasso {
                        // Says that a second tap opens the settings.
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: 6))
                            .foregroundStyle(Theme.accent)
                            .offset(x: 3)
                    }
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .popover(isPresented: isOpen(tool), arrowEdge: .leading) {
            ToolSettings(tools: tools, tool: tool)
        }
    }

    private func isOpen(_ tool: Tool) -> Binding<Bool> {
        Binding(get: { openSettings == tool }, set: { if !$0 { openSettings = nil } })
    }
}

/// A short stroke in the color and width of a pen.
struct PresetSymbol: View {
    let preset: Preset
    let isDark: Bool

    var body: some View {
        if preset.isHighlighter {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 22, height: 9)
        } else {
            Wave()
                .stroke(color, style: StrokeStyle(lineWidth: min(max(preset.width * 0.9, 1.4), 6), lineCap: .round))
                .frame(width: 22, height: 9)
        }
    }

    private var color: Color {
        Self.color(preset.color, isDark: isDark)
    }

    /// Dark paper changes dark ink to light, and a swatch has to look like the ink.
    static func color(_ rgba: UInt32, isDark: Bool) -> Color {
        let stored = PageColor(rgba: rgba).platformColor
        return Color(uiColor: isDark ? PKInkingTool.convertColor(stored, from: .light, to: .dark) : stored)
    }

    private struct Wave: Shape {
        nonisolated func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.2))
                path.addCurve(
                    to: CGPoint(x: rect.maxX, y: rect.midY - rect.height * 0.2),
                    control1: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.minY - rect.height * 0.7),
                    control2: CGPoint(x: rect.minX + rect.width * 0.6, y: rect.maxY + rect.height * 0.7)
                )
            }
        }
    }
}
