import NotebookFormat
import NotebookRender
import SwiftUI

/// What can be done with what is selected. It appears beside the selection and never on top of it.
struct SelectionBar: View {
    static let height: CGFloat = 52
    private static let colors: [UInt32] = [0x1C22_30FF, 0x2C62_B8FF, 0xC23B_2CFF, 0x2E7D_32FF]

    let isDark: Bool
    /// A connector that is selected alone. It has buttons of its own.
    var connector: PageConnector?
    let perform: (SelectionAction) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.colors, id: \.self) { color in
                ColorButton(color: color, isSelected: false, isDark: isDark) { perform(.recolor(color)) }
            }
            divider
            if let connector {
                ConnectorButtons(connector: connector, perform: perform)
                divider
            }
            Button("Duplicate", systemImage: "plus.square.on.square") { perform(.duplicate) }
                .frame(width: 44, height: 44)
            Button("Delete", systemImage: "trash", role: .destructive) { perform(.delete) }
                .frame(width: 44, height: 44)
                .accessibilityIdentifier("deleteSelection")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .glassEffect(.regular, in: .capsule)
    }

    private var divider: some View {
        Divider()
            .frame(height: 24)
            .padding(.horizontal, 6)
    }

    /// How wide it is with these buttons. It has to stay on the screen.
    private var width: CGFloat {
        let buttons = CGFloat(connector == nil ? 2 : 5)
        let dividers = CGFloat(connector == nil ? 1 : 2)
        return 20 + CGFloat(Self.colors.count) * 46 + buttons * 46 + dividers * 15
    }

    /// Above the selection, or below it if there is no room. The tools at the bottom would cover it.
    func position(for selection: CGRect, in size: CGSize, tools: RailEdge) -> CGPoint {
        let distance = Self.height / 2 + 24
        let above = selection.minY - distance
        let lowest = size.height - Self.height - (tools == .bottom ? PageMargins.gutter : 0)
        let y = min(above > Self.height ? above : selection.maxY + distance, lowest)
        let margin = min(width / 2 + 8, size.width / 2)
        return CGPoint(x: min(max(selection.midX, margin), size.width - margin), y: y)
    }
}
