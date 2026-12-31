import NotebookFormat
import NotebookGeometry
import NotebookRender
import SwiftUI

/// What can be done with what is selected. It appears beside the selection and never on top of it.
struct SelectionBar: View {
    static let height: CGFloat = 52
    private static let button: CGFloat = 44
    private static let colors: [UInt32] = [0x1C22_30FF, 0x2C62_B8FF, 0xC23B_2CFF, 0x2E7D_32FF]

    let isDark: Bool
    /// `nil` if only strokes are selected.
    let style: SelectionStyle?
    let perform: (SelectionAction) -> Void

    var body: some View {
        HStack(spacing: 2) {
            if style?.isLocked == true {
                Button("Unlock", systemImage: "lock.open") { perform(.arrange(.lock(false))) }
                    .frame(width: Self.button, height: Self.button)
            } else {
                changes
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .glassEffect(.regular, in: .capsule)
    }

    @ViewBuilder
    private var changes: some View {
        ForEach(Self.colors, id: \.self) { color in
            ColorButton(color: color, isSelected: false, isDark: isDark) { perform(.look(.color(color))) }
        }
        if let style, style.canBeStyled {
            let line = style.line ?? LineStyle(color: .black, width: 0)
            divider
            if style.hasShapes { FillButton(color: style.fill, isDark: isDark, perform: perform) }
            LineButton(line: line, perform: perform)
            if let connector = style.connector { ConnectorButtons(connector: connector, perform: perform) }
            if style.canHaveText {
                Button("Text", systemImage: "character.cursor.ibeam") { perform(.type) }
                    .frame(width: Self.button, height: Self.button)
            }
        }
        divider
        Button("Duplicate", systemImage: "plus.square.on.square") { perform(.duplicate) }
            .frame(width: Self.button, height: Self.button)
        if let style, !style.items.isEmpty { ArrangeMenu(style: style, perform: perform) }
        Button("Delete", systemImage: "trash", role: .destructive) { perform(.delete) }
            .frame(width: Self.button, height: Self.button)
            .accessibilityIdentifier("deleteSelection")
    }

    private var divider: some View {
        Divider()
            .frame(height: 24)
            .padding(.horizontal, 6)
    }

    /// How wide it is with these buttons. It has to stay on the screen.
    private var width: CGFloat {
        guard style?.isLocked != true else { return Self.button + 20 }
        var buttons: CGFloat = style?.items.isEmpty == false ? 3 : 2
        if style?.canBeStyled == true { buttons += 1 }
        if style?.hasShapes == true { buttons += 1 }
        if style?.connector != nil { buttons += 3 }
        if style?.canHaveText == true { buttons += 1 }
        return 20 + CGFloat(Self.colors.count) * 46 + buttons * (Self.button + 2) + 2 * 15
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
