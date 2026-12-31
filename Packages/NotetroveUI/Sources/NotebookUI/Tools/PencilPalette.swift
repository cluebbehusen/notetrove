import NotebookEditing
import SwiftUI

/// Where the palette was asked for.
struct PalettePlace: Equatable {
    /// In the coordinates of the window.
    let tip: CGPoint
    /// The direction of the hand, seen from the tip, in radians and clockwise from the right.
    let handAngle: CGFloat
}

/// The tools at the tip of the Pencil. All of them are in the rail and the toolbar too.
struct PencilPalette: View {
    let tools: ToolModel
    let session: NotebookSession
    let layout: PaletteLayout
    let isDark: Bool
    let undo: () -> Void
    let close: () -> Void

    static func itemCount(for tools: ToolModel) -> Int {
        tools.presets.count + 3
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            glass
            ForEach(Array(tools.presets.enumerated()), id: \.element.id) { index, preset in
                item(index, PenNames.name(of: preset), isActive: tools.preset == preset) {
                    choose(.pen(preset.id))
                } symbol: {
                    PenSymbol(preset: preset, isDark: isDark)
                }
            }
            item(tools.presets.count, "Eraser", isActive: tools.tool == .eraser) {
                choose(.eraser)
            } symbol: {
                Image(systemName: "eraser")
            }
            item(tools.presets.count + 1, "Lasso", isActive: tools.tool == .lasso) {
                choose(.lasso)
            } symbol: {
                Image(systemName: "lasso")
            }
            // It stays open for this one, because people often take back several steps.
            item(tools.presets.count + 2, "Undo", isActive: false) {
                undo()
            } symbol: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(!session.canUndo && !session.isTyping)
        }
        .font(.system(size: 19))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pencil palette")
        .accessibilityIdentifier("palette")
        .accessibilityAction(.escape, close)
    }

    private func choose(_ tool: Tool) {
        tools.tool = tool
        close()
    }

    private func item(
        _ index: Int,
        _ name: String,
        isActive: Bool,
        action: @escaping () -> Void,
        @ViewBuilder symbol: () -> some View
    ) -> some View {
        Button(action: action) {
            symbol()
                .frame(width: PaletteLayout.itemSize, height: PaletteLayout.itemSize)
                .background { if isActive { ActiveToolMark() } }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityIdentifier("palette-\(name)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .position(layout.items[index])
    }

    private var glass: some View {
        let shape = PaletteShape(layout: layout)
        return Color.clear
            .contentShape(shape)
            // A tap between two buttons does nothing. It would reach the page otherwise.
            .onTapGesture {}
            .glassEffect(.regular, in: shape)
            .frame(width: layout.frame.width, height: layout.frame.height)
            .position(x: layout.frame.midX, y: layout.frame.midY)
            .accessibilityHidden(true)
    }
}

/// The ring around the tool in use.
struct ActiveToolMark: View {
    var body: some View {
        Circle()
            .fill(Theme.accent.opacity(0.16))
            .strokeBorder(Theme.accent, lineWidth: 1.5)
            .padding(3)
    }
}

private struct PaletteShape: Shape {
    let layout: PaletteLayout

    nonisolated func path(in rect: CGRect) -> Path {
        let width = PaletteLayout.itemSize + 2 * PaletteLayout.padding
        switch layout.shape {
        case .box:
            return Path(roundedRect: rect, cornerRadius: width / 2, style: .continuous)
        case .arc:
            let center = CGPoint(x: layout.center.x - layout.frame.minX, y: layout.center.y - layout.frame.minY)
            let line = Path { path in
                path.addArc(
                    center: center,
                    radius: layout.radius,
                    startAngle: .radians(layout.angles.lowerBound),
                    endAngle: .radians(layout.angles.upperBound),
                    clockwise: false
                )
            }
            return line.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }
}
