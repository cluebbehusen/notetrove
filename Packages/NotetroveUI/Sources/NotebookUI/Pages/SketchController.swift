import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// Makes a clean shape out of a rough one when the pen rests at its end.
///
/// The pen can stay down to change the size. Undo brings back what was drawn.
final class SketchController {
    private static let rest = Duration.milliseconds(450)
    /// How far a resting pen can move, in points of the screen.
    private static let stillness: CGFloat = 3
    /// A pen that is lifted moves a little. That must not change the size.
    private static let shortestDrag: CGFloat = 6

    private struct Held {
        let page: PageView
        /// As it was recognized.
        let original: PageShape
        var shape: PageShape
        /// The stroke that the shape replaces.
        let stroke: Stroke
        /// The corner that the pen holds, and where the pen is while the shape has its first size. `nil` until it moves.
        var grip: (corner: ResizeHandle, pen: PagePoint)?
    }

    private unowned let pages: PagesController
    private let preview: ShapePreview
    private lazy var feedback = UICanvasFeedbackGenerator(view: pages.view)
    private var way: [CGPoint] = []
    /// Where the pen came to rest, and since when.
    private var resting: (point: CGPoint, since: ContinuousClock.Instant)?
    private var waiting: Task<Void, Never>?
    private var held: Held?

    init(_ pages: PagesController) {
        self.pages = pages
        preview = ShapePreview(in: pages.content.layer)
    }

    /// Whether the pen holds a shape. PencilKit has given up the stroke by then.
    var isHolding: Bool { held != nil }

    func pen(_ phase: PenGesture.Phase, _ points: [CGPoint]) {
        switch phase {
        case .began:
            way = points
            resting = points.first.map { ($0, .now) }
            waitForRest()
        case .moved:
            if held == nil { follow(points) } else { size(to: points.last) }
        case .ended, .cancelled:
            waiting?.cancel()
            finish()
            way = []
            resting = nil
        }
    }

    // MARK: Resting

    private func follow(_ points: [CGPoint]) {
        way += points
        guard let last = points.last else { return }
        let start = resting?.point ?? last
        if hypot(last.x - start.x, last.y - start.y) * pages.scrollView.zoomScale > Self.stillness {
            resting = (last, .now)
        }
    }

    private func waitForRest() {
        waiting?.cancel()
        waiting = Task { [weak self] in
            var wait = Self.rest
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: wait)
                } catch {
                    return
                }
                guard let self, let since = resting?.since else { return }
                wait = Self.rest - since.duration(to: .now)
                guard wait <= .zero else { continue }
                if makeShape() { return }
                // Someone can stop on the way and go on. The next rest is another chance.
                resting?.since = .now
                wait = Self.rest
            }
        }
    }

    // MARK: Making a shape

    /// Returns `false` if what was drawn looks like none.
    @discardableResult
    func makeShape() -> Bool {
        guard let preset = pages.tools.preset, !preset.isHighlighter, let start = way.first,
            let target = pages.pageForStroke(at: start)
        else { return false }
        let points = way.map { PagePoint(target.view.convert($0, from: pages.content)) }
        let color = PageColor(rgba: preset.color)
        guard case .shape(let kind, let frame, let rotation)? = ShapeSketch(points),
            let stroke = Stroke(
                along: points,
                ink: preset.inkType,
                color: color,
                width: preset.width,
                id: target.page.freeID(for: .random())
            )
        else { return false }
        // The stroke has to go to the page first. PencilKit keeps it if that isn't possible.
        guard target.page.adding([stroke], forHighlights: false) != nil else { return false }
        var shape = PageShape(kind: kind, frame: frame, stroke: LineStyle(color: color, width: preset.width))
        shape.rotation = rotation
        held = Held(page: target.view, original: shape, shape: shape, stroke: stroke)
        pages.giveUpStroke(on: target.page.page.id)
        preview.show(shape, on: target.view)
        if let last = way.last { feedback.pathCompleted(at: pages.view.convert(last, from: pages.content)) }
        return true
    }

    private func size(to point: CGPoint?) {
        guard let point, let old = held, let last = way.last else { return }
        let pen = PagePoint(old.page.convert(point, from: pages.content))
        let grip: (corner: ResizeHandle, pen: PagePoint)
        if let known = old.grip {
            grip = known
        } else {
            let distance = hypot(point.x - last.x, point.y - last.y)
            let least = Self.shortestDrag / pages.scrollView.zoomScale
            guard distance > least else { return }
            // The first movement that is seen can already be a long one. Only the tolerance doesn't count.
            let part = least / distance
            let start = CGPoint(x: last.x + (point.x - last.x) * part, y: last.y + (point.y - last.y) * part)
            grip = (old.original.nearestCorner(to: pen), PagePoint(old.page.convert(start, from: pages.content)))
            held?.grip = grip
        }
        let corner = old.original.place(of: grip.corner)
        var shape = old.original
        if shape.frame.width == shape.frame.height {
            let fixed = shape.place(of: grip.corner.opposite)
            let length = max(grip.pen.distance(to: fixed), 1)
            shape = shape.scaled(by: pen.distance(to: fixed) / length, holding: grip.corner)
        } else {
            shape = shape.resized(moving: grip.corner, to: corner + pen - grip.pen)
        }
        held?.shape = shape
        preview.show(shape, on: old.page)
    }

    // MARK: Finishing

    /// Puts what was drawn on the page, and then the shape in its place. Those are two steps, so that undo leads back
    /// to the stroke.
    func finish() {
        guard let held else { return }
        self.held = nil
        pages.finishShape()
        let (session, page) = (pages.session, held.page.page)
        guard let before = session.pages[page]?.loaded,
            let drawn = before.adding([held.stroke], forHighlights: false),
            session.perform(.contents([page: [drawn]])),
            let loaded = session.pages[page]?.loaded
        else {
            preview.hide()
            pages.editor.hasLostStroke = true
            return
        }
        let erased = loaded.changes(
            of: PageSelection(strokes: [held.stroke.id]),
            strokes: { _ in [] },
            shapes: { [$0] }
        )
        session.perform(
            .contents([page: erased + [.items(.adding([.object(held.shape.fields)], to: loaded))]])
        )
        pages.show(page) { [self] in
            if self.held == nil { preview.hide() }
        }
    }
}
