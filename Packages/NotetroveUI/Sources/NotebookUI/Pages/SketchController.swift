import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// Makes a clean shape or a connector out of a rough one when the pen rests at its end.
///
/// The pen can stay down to change the size, or where a line ends. Undo brings back what was drawn.
final class SketchController {
    private static let rest = Duration.milliseconds(450)
    /// How far a resting pen can move, in points of the screen.
    private static let stillness: CGFloat = 3
    /// A pen that is lifted moves a little. That must not change the size.
    private static let shortestDrag: CGFloat = 6

    private struct Held {
        let page: PageView
        let preset: Preset
        /// As it was recognized.
        let original: PageItem
        var item: PageItem
        /// What the pen has drawn. It also went on after it had rested, and someone may have been writing.
        var way: [PagePoint]
        /// Where a line ended before it was attached to something.
        let tip: PagePoint?
        /// Where the pen is while the item has its first size. `nil` until it moves.
        var start: PagePoint?
    }

    private unowned let pages: PagesController
    private let preview: ItemPreview
    private let mark: ConnectionMark
    private lazy var feedback = UICanvasFeedbackGenerator(view: pages.view)
    private var way: [CGPoint] = []
    /// Where the pen came to rest, and since when.
    private var resting: (point: CGPoint, since: ContinuousClock.Instant)?
    private var waiting: Task<Void, Never>?
    private var held: Held?

    init(_ pages: PagesController) {
        self.pages = pages
        preview = ItemPreview(in: pages.content.layer)
        mark = ConnectionMark(pages)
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
            if let page = held?.page {
                held?.way += points.map { PagePoint(page.convert($0, from: pages.content)) }
                size(to: points.last)
            } else {
                follow(points)
            }
        case .ended, .cancelled:
            waiting?.cancel()
            if let page = held?.page {
                held?.way += points.map { PagePoint(page.convert($0, from: pages.content)) }
            }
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
        let style = LineStyle(color: PageColor(rgba: preset.color), width: preset.width)
        guard let sketch = ShapeSketch(points), let stroke = stroke(along: points, preset, on: target.page) else {
            return false
        }
        // The stroke has to go to the page first. PencilKit keeps it if that isn't possible.
        guard target.page.adding([stroke], forHighlights: false) != nil else { return false }
        let item = item(sketch, style, on: target)
        held = Held(page: target.view, preset: preset, original: item, item: item, way: points, tip: sketch.tip)
        pages.giveUpStroke(on: target.page.page.id)
        preview.show([item], on: target.view)
        if let last = way.last { feedback.pathCompleted(at: pages.view.convert(last, from: pages.content)) }
        return true
    }

    private func stroke(along way: [PagePoint], _ preset: Preset, on page: LoadedPage) -> Stroke? {
        Stroke(
            along: way,
            ink: preset.inkType,
            color: PageColor(rgba: preset.color),
            width: preset.width,
            id: page.freeID(for: .random())
        )
    }

    private func item(_ sketch: ShapeSketch, _ style: LineStyle, on target: PagesController.Target) -> PageItem {
        func connector(_ from: PagePoint, _ to: PagePoint, _ head: PageConnector.Head) -> PageItem {
            var connector = PageConnector(from: from, to: to, stroke: style, end: head)
            connector.from = mark.end(at: from, from: to, besides: nil, on: target.view, showing: false)
            connector.to = mark.end(at: to, from: from, besides: connector.from, on: target.view)
            let shapes = target.page.shapes
            // Level with the place where it is attached now.
            return .connector(connector.routed(among: shapes).leveled.routed(among: shapes))
        }
        switch sketch {
        case .line(let from, let to): return connector(from, to, .none)
        case .arrow(let from, let to): return connector(from, to, .arrow)
        case .shape(let kind, let frame, let rotation):
            var shape = PageShape(kind: kind, frame: frame, stroke: style)
            shape.rotation = rotation
            return .shape(shape)
        }
    }

    private func size(to point: CGPoint?) {
        guard let point, let held, let last = way.last else { return }
        let pen = PagePoint(held.page.convert(point, from: pages.content))
        let start: PagePoint
        if let known = held.start {
            start = known
        } else {
            let distance = hypot(point.x - last.x, point.y - last.y)
            let least = Self.shortestDrag / pages.scrollView.zoomScale
            guard distance > least else { return }
            // The first movement that is seen can already be a long one. Only the tolerance doesn't count.
            let part = least / distance
            let edge = CGPoint(x: last.x + (point.x - last.x) * part, y: last.y + (point.y - last.y) * part)
            start = PagePoint(held.page.convert(edge, from: pages.content))
            self.held?.start = start
        }
        let item: PageItem
        switch held.original {
        case .shape(let shape): item = .shape(shape.sized(from: start, to: pen))
        case .connector(let line):
            item = .connector(self.line(line, on: held.page, to: (held.tip ?? start) + pen - start))
        case .ink, .group, .other: return
        }
        self.held?.item = item
        preview.show([item], on: held.page)
    }

    private func line(_ line: PageConnector, on page: PageView, to tip: PagePoint) -> PageConnector {
        var line = line
        line.to = mark.end(at: tip, from: line.ends[0], besides: line.from, on: page)
        return line.leveled.routed(among: pages.session.pages[page.page]?.loaded?.shapes ?? [:])
    }

    // MARK: Finishing

    /// Puts what was drawn on the page, and then the shape in its place. Those are two steps, so that undo leads back
    /// to the stroke.
    func finish() {
        guard let held else { return }
        self.held = nil
        mark.hide()
        pages.finishShape()
        let (session, page) = (pages.session, held.page.page)
        guard let before = session.pages[page]?.loaded,
            let stroke = stroke(along: held.way, held.preset, on: before),
            let drawn = before.adding([stroke], forHighlights: false),
            session.perform(.contents([page: [drawn]])),
            let loaded = session.pages[page]?.loaded
        else {
            preview.hide()
            pages.editor.hasLostStroke = true
            return
        }
        let erased = loaded.changes(
            of: PageSelection(strokes: [stroke.id]),
            strokes: { _ in [] },
            items: { [$0] }
        )
        session.perform(.contents([page: erased + [.items(.adding([held.item], to: loaded))]]))
        pages.show(page) { [self] in
            if self.held == nil { preview.hide() }
        }
    }
}

extension ShapeSketch {
    fileprivate var tip: PagePoint? {
        switch self {
        case .line(_, let tip), .arrow(_, let tip): tip
        case .shape: nil
        }
    }
}

extension PageConnector {
    /// A free end is exactly level with the start or below it if it nearly was.
    fileprivate var leveled: PageConnector {
        guard case .free(let end) = to else { return self }
        var line = self
        line.to = .free(ShapeSketch.leveled(end, from: ends[0]))
        return line
    }
}

extension PageShape {
    /// The pen holds the corner that it is next to. A square or a circle stays one.
    fileprivate func sized(from start: PagePoint, to pen: PagePoint) -> PageShape {
        let corner = nearestCorner(to: start)
        guard frame.width == frame.height else {
            return resized(moving: corner, to: place(of: corner) + pen - start)
        }
        let fixed = place(of: corner.opposite)
        return scaled(by: pen.distance(to: fixed) / max(start.distance(to: fixed), 1), holding: corner)
    }
}
