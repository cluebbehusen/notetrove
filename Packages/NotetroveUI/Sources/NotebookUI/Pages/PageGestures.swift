import NotebookEditing
import NotebookFormat
import PencilKit
import UIKit

/// Decides what a pen and a finger do on the pages.
///
/// The pen makes marks, and fingers scroll and move things. If fingers draw too, two of them scroll.
final class PageGestures: NSObject {
    private unowned let pages: PagesController
    /// For the eraser and the lasso.
    private let pen = PenGesture(.takesAll)
    /// Sees the strokes that PencilKit draws.
    private let sketch = PenGesture(.watches)
    /// Moves what is selected.
    private let finger = PenGesture(.takesDrags)
    private let tap = UITapGestureRecognizer()
    /// Opens a canvas, whatever the tool.
    private let open = UITapGestureRecognizer()
    /// The tool that the current movement began with. It can be changed on the way.
    private var usedTool: Tool?
    /// Whether a finger moves the selection.
    private var isFingerDown = false
    private var knownTool: Tool?

    init(_ pages: PagesController) {
        self.pages = pages
    }

    func attach() {
        pen.onPen = { [weak self] phase, positions in self?.pen(phase, positions) }
        sketch.onPen = { [weak self] phase, positions in
            guard let self else { return }
            pages.sketch.pen(phase, contentPoints(positions))
        }
        finger.onPen = { [weak self] phase, positions in self?.finger(phase, positions) }
        // One of two fingers can be on the selection while they zoom.
        finger.canBegin = { [weak self] in self?.pages.touches.isTwoFingerGesture == false }
        tap.addTarget(self, action: #selector(select))
        open.addTarget(self, action: #selector(openCanvas))
        for recognizer in [pen, sketch, finger, tap, open] {
            recognizer.delegate = self
            pages.scrollView.addGestureRecognizer(recognizer)
        }
    }

    func update() {
        let (tools, settings, scrollView) = (pages.tools, pages.settings, pages.scrollView)
        let pencil = [UITouch.TouchType.pencil.rawValue as NSNumber]
        let fingers = [UITouch.TouchType.direct, .indirectPointer].map { $0.rawValue as NSNumber }
        let drawing = settings.drawsWithFinger ? pencil + fingers : pencil
        pages.canvas.use(tools.preset)
        pages.canvas.view.drawingPolicy = settings.drawsWithFinger ? .anyInput : .pencilOnly
        pen.isEnabled = tools.preset == nil
        pen.allowedTouchTypes = drawing
        sketch.isEnabled = tools.preset?.isHighlighter == false && settings.holdsToMakeShapes
        sketch.allowedTouchTypes = drawing
        for recognizer in [finger, tap] {
            recognizer.isEnabled = !settings.drawsWithFinger
            recognizer.allowedTouchTypes = fingers
        }
        scrollView.panGestureRecognizer.allowedTouchTypes = fingers
        scrollView.panGestureRecognizer.minimumNumberOfTouches = settings.drawsWithFinger ? 2 : 1
        if tools.tool != knownTool, usedTool == nil {
            if tools.tool != .lasso { pages.selection.deselect() }
            knownTool = tools.tool
        }
    }

    private func contentPoints(_ positions: [CGPoint]) -> [CGPoint] {
        positions.map { pages.content.convert($0, from: pages.scrollView) }
    }

    private func pen(_ phase: PenGesture.Phase, _ positions: [CGPoint]) {
        if phase == .began {
            usedTool = pages.tools.tool
            pages.hover.hide()
        }
        if usedTool == .eraser {
            pages.eraser.pen(phase, contentPoints(positions))
        } else {
            pages.lasso.pen(phase, contentPoints(positions))
        }
        let isDown = phase == .began || phase == .moved
        if !isDown { usedTool = nil }
        pages.session.isPenDown = isDown
        pages.setDrawing(isDown, withPencil: pen.isPencil)
    }

    private func finger(_ phase: PenGesture.Phase, _ positions: [CGPoint]) {
        guard phase == .began || isFingerDown else { return }
        let points = contentPoints(positions)
        switch phase {
        case .began: _ = points.first.map(pages.selection.hold)
        case .moved: points.last.map(pages.selection.drag)
        case .ended: pages.selection.release()
        case .cancelled: pages.selection.cancel()
        }
        isFingerDown = phase == .began || phase == .moved
        pages.session.isPenDown = isFingerDown
        // The pages would scroll with the finger otherwise.
        pages.setDrawing(isFingerDown, withPencil: true)
    }

    /// The pen begins a stroke. A finger that is still down has nothing to say anymore.
    func letGo() {
        isFingerDown = false
        finger.isEnabled = false
        finger.isEnabled = !pages.settings.drawsWithFinger
        pages.selection.deselect()
    }

    @objc private func openCanvas() {
        guard let page = pages.canvasPreview(at: open.location(in: pages.content)) else { return }
        pages.editor.requestedCanvas = page
    }

    @objc private func select() {
        guard !pages.session.isPenDown else { return }
        pages.selection.tap(at: tap.location(in: pages.content), includingStrokes: false)
    }
}

extension PageGestures: UIGestureRecognizerDelegate {
    /// Two fingers scroll and zoom while a tool waits for one.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Someone moves the cursor, or writes into the text.
        guard !pages.selection.labels.contains(touch) else { return false }
        if gestureRecognizer === open {
            return pages.canvasPreview(at: touch.location(in: pages.content)) != nil
        }
        guard gestureRecognizer === finger else { return true }
        return !pages.session.isPenDown && pages.selection.canBeHeld(at: touch.location(in: pages.content))
    }
}

extension PagesController {
    /// In points of the screen.
    private static let edgeTolerance: CGFloat = 12

    /// Pages stay where they are while someone draws with the Pencil, even if a hand touches the screen.
    func setDrawing(_ isDrawing: Bool, withPencil isPencil: Bool) {
        let canScroll = !isDrawing || !isPencil
        scrollView.isScrollEnabled = canScroll
        scrollView.pinchGestureRecognizer?.isEnabled = canScroll
    }

    /// Where a stroke that begins at this point goes. Ink outside of a page can't be seen. A stroke may begin a little
    /// beside it, because an edge is easy to miss.
    func pageForStroke(at start: CGPoint) -> Target? {
        guard let target = editablePage(at: start) else { return nil }
        let distance = Self.edgeTolerance / scrollView.zoomScale / target.view.placeScale
        return target.view.bounds.insetBy(dx: -distance, dy: -distance).contains(target.point) ? target : nil
    }

    /// The canvas forgets the stroke that is being drawn. The pen still counts as down, because it holds a shape now.
    func giveUpStroke(on page: PageID) {
        canvas.discardStroke()
        session.isPenDown = true
        heldPage = page
        setDrawing(true, withPencil: touches.isPencilDown)
    }

    func finishShape() {
        setDrawing(false, withPencil: false)
        heldPage = nil
        canvas.waitForEnd()
    }
}
