import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import PencilKit
import UIKit

/// Follows the strokes that PencilKit draws until they are part of a page.
///
/// PencilKit reports a stroke only after the pen was lifted, because the last values for its pressure arrive late. Until
/// then the pen counts as down: pages keep their places, nothing is exchanged, and a notebook that is closed waits.
final class CanvasController: NSObject {
    private static let longestReport = Duration.seconds(1)

    /// A finished stroke that the canvas still shows.
    private struct Handover {
        /// Where the stroke is now, `nil` if it couldn't be added to a page.
        let page: PageID?
        let id: StrokeID
        /// Whether the page draws it, or has it on the screen already.
        var state = State.waiting

        enum State {
            case waiting, drawing, shown
        }
    }

    let view = LiveCanvas(frame: .zero)
    private unowned let pages: PagesController
    /// The page whose coordinates the canvas has, and the point of it at which they begin. PencilKit takes no strokes at
    /// negative coordinates and isn't precise at large ones, so they begin a little before what can be seen.
    private var base: (page: PageID, origin: CGPoint)?
    private var basePlace: PageLayout.Place? {
        base.flatMap { base in pages.place(of: base.page)?.beginning(at: base.origin) }
    }
    private var shownPreset: Preset?
    private var isDrawing = false
    /// How many strokes were begun and not reported yet.
    private var unreported = 0
    private var reportTimeout: Task<Void, Never>?
    private var handovers: [UUID: Handover] = [:]

    init(_ pages: PagesController) {
        self.pages = pages
        super.init()
        view.delegate = self
    }

    func use(_ preset: Preset?) {
        view.isUserInteractionEnabled = preset != nil
        guard let preset, preset != shownPreset else { return }
        view.tool = preset.pencilKitTool
        shownPreset = preset
    }

    /// Covers what can be seen, whatever the scroll position.
    func place() {
        guard !isDrawing else { return }
        let scrollView = pages.scrollView
        view.frame = scrollView.bounds
        // Strokes on the canvas, and those that will be reported, have the coordinates of the current base.
        if unreported == 0, handovers.isEmpty {
            base = pages.pageForPen.flatMap { page in pages.beginning(on: page).map { (page, $0) } }
        }
        guard let place = basePlace else { return }
        let origin = pages.content.convert(place.frame.origin, to: scrollView)
        view.align(
            to: CGPoint(x: origin.x - scrollView.bounds.minX, y: origin.y - scrollView.bounds.minY),
            zoom: scrollView.zoomScale * place.scale
        )
    }

    /// Ends the stroke that is being drawn without a result.
    func discardStroke() {
        guard isDrawing else { return }
        view.drawingGestureRecognizer.isEnabled = false
        view.drawingGestureRecognizer.isEnabled = true
        unreported = max(unreported - 1, 0)
        endStroke()
    }

    private func endStroke() {
        isDrawing = false
        pages.setDrawing(false, withPencil: false)
        waitForEnd()
    }

    /// Cleans up as soon as PencilKit has reported everything.
    func waitForEnd() {
        if unreported == 0 {
            finishReports()
        } else {
            waitForReports()
        }
    }

    /// PencilKit doesn't say when a stroke has come to nothing.
    private func waitForReports() {
        reportTimeout?.cancel()
        reportTimeout = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.longestReport)
                self?.finishReports()
            } catch {
                // Another stroke has begun, or the report has arrived.
            }
        }
    }

    private func finishReports() {
        guard !isDrawing else { return }
        reportTimeout?.cancel()
        unreported = 0
        pages.session.isPenDown = pages.sketch.isHolding
        showStrokes()
        clear()
    }
}

// MARK: - Strokes

extension CanvasController: PKCanvasViewDelegate {
    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        reportTimeout?.cancel()
        isDrawing = true
        pages.gestures.letGo()
        unreported += 1
        pages.session.isPenDown = true
        pages.setDrawing(true, withPencil: pages.touches.isPencilDown)
        if pages.touches.isTwoFingerGesture || !canBeginStroke {
            discardStroke()
        }
    }

    private var canBeginStroke: Bool {
        pages.pageForStroke(at: view.drawingGestureRecognizer.location(in: pages.content)) != nil
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        guard isDrawing else { return }
        endStroke()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        for stroke in view.drawing.strokes where handovers[stroke.id] == nil {
            handovers[stroke.id] = handOver(stroke)
            unreported = max(unreported - 1, 0)
        }
        if !isDrawing, unreported == 0 {
            finishReports()
        }
    }

    /// Makes a finished stroke part of the page under its beginning.
    private func handOver(_ stroke: PKStroke) -> Handover {
        let lost = Handover(page: nil, id: StrokeID(stroke.id), state: .shown)
        guard let start = stroke.path.first?.location else { return lost }
        guard let place = basePlace,
            let target = pages.editablePage(at: place.contentPoint(start)),
            let id = add(stroke, startingAt: start, scale: place.scale, to: target)
        else {
            pages.editor.hasLostStroke = true
            return lost
        }
        return Handover(page: target.page.page.id, id: id)
    }

    private func add(
        _ stroke: PKStroke,
        startingAt start: CGPoint,
        scale: CGFloat,
        to target: PagesController.Target
    ) -> StrokeID? {
        let page = target.page
        let isHighlight = stroke.ink.inkType == .marker
        let offset = CGPoint(x: target.point.x - start.x, y: target.point.y - start.y)
        guard var new = Stroke(stroke, id: page.freeID(for: StrokeID(stroke.id)), offset: offset) else { return nil }
        // The canvas has the scale of its own page, which another one doesn't have to share.
        let change = scale / target.view.placeScale
        if abs(change - 1) > 0.001 {
            let center = PagePoint(x: target.point.x, y: target.point.y)
            new.transform = new.transform.followed(by: .turning(by: 0, scaledBy: change, around: center))
        }
        guard let addition = page.adding([new], forHighlights: isHighlight) else { return nil }
        target.view.leaveToCanvas(new.id)
        return pages.session.perform(.contents([page.page.id: [addition]])) ? new.id : nil
    }

    /// Lets the pages show the strokes that they have got.
    private func showStrokes() {
        let waiting = handovers.filter { $0.value.state == .waiting }
        for (page, strokes) in Dictionary(grouping: waiting, by: \.value.page) {
            guard let page else { continue }
            let keys = strokes.map(\.key)
            for key in keys {
                handovers[key]?.state = .drawing
            }
            pages.showFromCanvas(Set(strokes.map(\.value.id)), on: page) { [weak self] in
                for key in keys {
                    self?.handovers[key]?.state = .shown
                }
                self?.clear()
            }
        }
    }

    /// Removes what the pages show. Changing the drawing of a canvas would end a stroke that is being drawn, and could
    /// drop one that is about to be reported.
    private func clear() {
        guard !pages.session.isPenDown else { return }
        let shown = Set(handovers.filter { $0.value.state == .shown }.keys)
        if !shown.isEmpty {
            view.remove(shown)
            for key in shown {
                handovers[key] = nil
            }
        }
        place()
    }
}
