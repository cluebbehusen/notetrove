import NotebookEditing
import SwiftUI

/// The tools that float above the pages: the rail, and the palette while it is open.
struct ToolOverlay: View {
    let tools: ToolModel
    let settings: AppSettings
    let session: NotebookSession
    let editor: EditorState
    let isDark: Bool
    let undo: () -> Void
    /// How far the rail has been dragged away from its edge.
    @State private var drag: CGSize?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        GeometryReader { geometry in
            ToolRail(
                tools: tools,
                edge: settings.railEdge,
                isDark: isDark,
                openSettings: Bindable(editor).openSettings
            )
            .offset(drag ?? .zero)
            .highPriorityGesture(dragging(in: geometry.frame(in: .global)))
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: settings.railEdge.alignment)
            .animation(reducesMotion ? nil : Theme.opening, value: settings.railEdge)
            if let place = editor.palette {
                palette(at: place, in: geometry)
            }
        }
        .animation(reducesMotion ? .easeOut(duration: 0.15) : Theme.opening, value: editor.palette)
    }

    private func palette(at place: PalettePlace, in geometry: GeometryProxy) -> some View {
        let origin = geometry.frame(in: .global).origin
        let tip = CGPoint(x: place.tip.x - origin.x, y: place.tip.y - origin.y)
        let layout = PaletteLayout(
            settings.palette,
            count: PencilPalette.itemCount(for: tools),
            tip: tip,
            handAngle: place.handAngle,
            in: CGRect(origin: .zero, size: geometry.size).insetBy(dx: 4, dy: 4)
        )
        let anchor = UnitPoint(x: tip.x / geometry.size.width, y: tip.y / geometry.size.height)
        return PencilPalette(tools: tools, session: session, layout: layout, isDark: isDark, undo: undo) {
            editor.palette = nil
        }
        .transition(reducesMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.7, anchor: anchor)))
    }

    /// The rail follows the finger, and goes to the nearest edge afterwards.
    private func dragging(in frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { drag = $0.translation }
            .onEnded { value in
                let position = CGPoint(x: value.location.x - frame.minX, y: value.location.y - frame.minY)
                withAnimation(reducesMotion ? nil : Theme.opening) {
                    settings.railEdge = RailEdge(nearestTo: position, in: frame.size)
                    drag = nil
                }
            }
    }
}
