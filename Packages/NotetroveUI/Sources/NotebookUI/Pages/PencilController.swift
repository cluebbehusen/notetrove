import NotebookEditing
import UIKit

/// Does what someone has chosen for double-tap and squeeze in the settings of the iPad.
final class PencilController: NSObject, UIPencilInteractionDelegate {
    private unowned let pages: PagesController

    init(_ pages: PagesController) {
        self.pages = pages
        super.init()
        pages.view.addInteraction(UIPencilInteraction(delegate: self))
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        perform(UIPencilInteraction.preferredTapAction, pose: tap.hoverPose)
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        perform(UIPencilInteraction.preferredSqueezeAction, pose: squeeze.hoverPose)
    }

    private func perform(_ action: UIPencilPreferredAction, pose: UIPencilHoverPose?) {
        guard !pages.session.isPenDown else { return }
        let tools = pages.tools
        switch action {
        case .switchEraser: tools.toggleEraser()
        case .switchPrevious: tools.switchToPreviousTool()
        case .showContextualPalette: togglePalette(at: pose)
        case .showColorPalette, .showInkAttributes: pages.editor.openSettings = tools.tool == .lasso ? nil : tools.tool
        case .ignore, .runSystemShortcut: break
        @unknown default: break
        }
    }

    func togglePalette(at pose: UIPencilHoverPose? = nil) {
        guard pages.editor.palette == nil else {
            pages.editor.palette = nil
            return
        }
        guard let view = pages.view else { return }
        let last = pages.touches.lastPosition.map { view.convert($0, from: pages.scrollView) }
        let middle = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let tip = pose?.location ?? last.flatMap { view.bounds.contains($0) ? $0 : nil } ?? middle
        // The Pencil leans toward the hand. Without a pose, the hand is probably on the side without the rail.
        let handAngle = pose?.azimuthAngle ?? (pages.settings.railEdge == .right ? 3 * .pi / 4 : .pi / 4)
        pages.editor.palette = PalettePlace(tip: view.convert(tip, to: nil), handAngle: handAngle)
    }
}
