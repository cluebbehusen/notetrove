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
                    PenSymbol(preset: preset, isDark: isDark)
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
