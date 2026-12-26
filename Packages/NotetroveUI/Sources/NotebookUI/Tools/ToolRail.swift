import NotebookFormat
import NotebookRender
import PencilKit
import SwiftUI

/// The side of the screen that the tools are on.
enum RailEdge: String, CaseIterable {
    case left, right, bottom

    var alignment: Alignment {
        switch self {
        case .left: .leading
        case .right: .trailing
        case .bottom: .bottom
        }
    }

    /// The edge that is nearest to a position.
    init(nearestTo point: CGPoint, in size: CGSize) {
        let distances: [(RailEdge, CGFloat)] = [
            (.left, point.x), (.right, size.width - point.x), (.bottom, size.height - point.y),
        ]
        self = distances.min { $0.1 < $1.1 }?.0 ?? .left
    }
}

/// The tools beside the page. The rail has a gutter of its own and never covers writing at the usual zoom.
struct ToolRail: View {
    let tools: ToolModel
    let edge: RailEdge
    let isDark: Bool
    @Binding var openSettings: Tool?

    private var isVertical: Bool { edge != .bottom }

    var body: some View {
        let layout = isVertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        layout {
            ForEach(tools.presets) { preset in
                button(for: .pen(preset.id)) {
                    PresetSymbol(preset: preset, isDark: isDark)
                }
                .accessibilityLabel(PenNames.name(of: preset))
            }
            Rectangle()
                .fill(.separator)
                .frame(width: isVertical ? 24 : 1, height: isVertical ? 1 : 24)
                .padding(isVertical ? .vertical : .horizontal, 6)
                .accessibilityHidden(true)
            button(for: .eraser) { Image(systemName: "eraser") }
                .accessibilityLabel("Eraser")
                .accessibilityIdentifier("eraser")
            button(for: .lasso) { Image(systemName: "lasso") }
                .accessibilityLabel("Lasso")
                .accessibilityIdentifier("lasso")
        }
        .font(.system(size: 19))
        .padding(isVertical ? .vertical : .horizontal, 6)
        .padding(isVertical ? .horizontal : .vertical, 2)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tools")
        .accessibilityIdentifier("rail")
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
                .background { if isActive { ActiveToolMark() } }
                .overlay(alignment: settingsMark.alignment) {
                    if isActive, tool != .lasso {
                        // Says that a second tap opens the settings.
                        Image(systemName: settingsMark.symbol)
                            .font(.system(size: 6))
                            .foregroundStyle(Theme.accent)
                            .offset(settingsMark.offset)
                    }
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .popover(isPresented: isOpen(tool), arrowEdge: popoverEdge) {
            ToolSettings(tools: tools, tool: tool)
                // The symbols of the rail have a fixed size, and text doesn't.
                .font(.body)
        }
    }

    private var settingsMark: (symbol: String, alignment: Alignment, offset: CGSize) {
        switch edge {
        case .left: ("arrowtriangle.right.fill", .trailing, CGSize(width: 3, height: 0))
        case .right: ("arrowtriangle.left.fill", .leading, CGSize(width: -3, height: 0))
        case .bottom: ("arrowtriangle.up.fill", .top, CGSize(width: 0, height: -3))
        }
    }

    private var popoverEdge: Edge {
        switch edge {
        case .left: .leading
        case .right: .trailing
        case .bottom: .bottom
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
