import SwiftUI

/// What can be done with the selected strokes. It appears beside the selection and never on top of it.
struct SelectionBar: View {
    static let height: CGFloat = 52
    private static let colors: [UInt32] = [0x1C22_30FF, 0x2C62_B8FF, 0xC23B_2CFF, 0x2E7D_32FF]

    let isDark: Bool
    let perform: (SelectionAction) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.colors, id: \.self) { color in
                ColorButton(color: color, isSelected: false, isDark: isDark) { perform(.recolor(color)) }
            }
            Divider()
                .frame(height: 24)
                .padding(.horizontal, 6)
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

    /// Above the selection, or below it if there is no room.
    static func position(for selection: CGRect, in geometry: GeometryProxy) -> CGPoint {
        let frame = geometry.frame(in: .local)
        let origin = geometry.frame(in: .global).origin
        let local = selection.offsetBy(dx: -origin.x, dy: -origin.y)
        let distance = Self.height / 2 + 18
        let above = local.minY - distance
        let y = above > Self.height ? above : min(local.maxY + distance, frame.maxY - Self.height)
        return CGPoint(x: min(max(local.midX, 200), frame.width - 180), y: y)
    }
}
