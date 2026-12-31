import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// Erases along the way of the pen: whole strokes and shapes, or only the ink that it touches.
final class EraserController {
    private unowned let pages: PagesController
    private let circle = CAShapeLayer()
    /// The page that this movement erases on. It keeps to one, even if the pen gets to another.
    private var page: PageView?
    private var last: PagePoint?
    /// Whether this movement has erased something. All of it is undone together.
    private var hasErased = false

    init(_ pages: PagesController) {
        self.pages = pages
        circle.fillColor = UIColor.systemGray.withAlphaComponent(0.15).cgColor
        circle.strokeColor = UIColor.systemGray.cgColor
        circle.isHidden = true
        circle.actions = ["position": NSNull(), "hidden": NSNull(), "path": NSNull(), "lineWidth": NSNull()]
        pages.content.layer.addSublayer(circle)
        circle.zPosition = 10
    }

    /// The size of the eraser stays the same on the screen, whatever the zoom.
    private var radius: CGFloat {
        pages.tools.eraserRadius / pages.scrollView.zoomScale
    }

    func pen(_ phase: PenGesture.Phase, _ points: [CGPoint]) {
        switch phase {
        case .began:
            page = points.first.flatMap(pages.editablePage)?.view
            hasErased = false
            last = nil
            move(points)
        case .moved: move(points)
        case .ended, .cancelled:
            move(points)
            page = nil
            circle.isHidden = true
        }
    }

    /// What a touch at this point would remove completely. The circle shows how far the eraser reaches.
    func preview(at point: CGPoint) -> (page: PageView, strokes: [Stroke], items: [PageItem])? {
        guard let target = pages.editablePage(at: point) else {
            hidePreview()
            return nil
        }
        showCircle(at: point)
        guard pages.tools.eraser == .wholeStrokes else { return nil }
        let way = [PagePoint(target.point), PagePoint(target.point)]
        let radius = radius / target.view.placeScale
        let strokes = target.page.editableLayers.flatMap(\.strokes)
        return (
            target.view, strokes.filter { isTouched($0, on: target.view.page, along: way, radius: radius) },
            items(on: target.page, along: way, radius: radius)
        )
    }

    func hidePreview() {
        if page == nil { circle.isHidden = true }
    }

    private func move(_ points: [CGPoint]) {
        guard let page, let end = points.last else { return }
        showCircle(at: end)
        var way = points.map { PagePoint(page.convert($0, from: pages.content)) }
        way.insert(last ?? way[0], at: 0)
        last = way.last
        erase(along: way, on: page)
    }

    private func erase(along way: [PagePoint], on page: PageView) {
        guard let loaded = pages.session.pages[page.page]?.loaded, loaded.isEditable else { return }
        let radius = radius / page.placeScale
        var changes = loaded.editableLayers.compactMap { layer -> ContentChange? in
            var replacements: [StrokeID: [Stroke]] = [:]
            for stroke in layer.strokes where isTouched(stroke, on: page.page, along: way, radius: radius) {
                switch pages.tools.eraser {
                case .wholeStrokes: replacements[stroke.id] = []
                case .partial:
                    replacements[stroke.id] =
                        InkEraser.remains(of: stroke, erasedAlong: way, radius: radius) { .random() }
                }
            }
            return InkChange.replacing(replacements, in: layer).map(ContentChange.ink)
        }
        if pages.tools.eraser == .wholeStrokes {
            let touched = PageSelection(items: Set(items(on: loaded, along: way, radius: radius).map(\.id)))
            changes += loaded.changes(of: touched, strokes: { [$0] }, items: { _ in [] })
        }
        guard !changes.isEmpty else { return }
        if pages.session.perform(.contents([page.page: changes]), joinsLast: hasErased) {
            hasErased = true
            pages.show(page.page)
        }
    }

    private func items(on page: LoadedPage, along way: [PagePoint], radius: CGFloat) -> [PageItem] {
        page.editableItems.filter { item in
            // A group could be far larger than what the eraser is on.
            if case .group = item { return false }
            let trace = ItemTrace(item)
            return zip(way, way.dropFirst()).contains { trace.isTouched(from: $0, to: $1, radius: radius) }
        }
    }

    private func isTouched(_ stroke: Stroke, on page: PageID, along way: [PagePoint], radius: CGFloat) -> Bool {
        let trace = pages.traces.trace(of: stroke, on: page)
        return zip(way, way.dropFirst()).contains { trace.isTouched(from: $0, to: $1, radius: radius) }
    }

    private func showCircle(at point: CGPoint) {
        let bounds = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
        circle.path = CGPath(ellipseIn: bounds, transform: nil)
        circle.lineWidth = 1 / pages.scrollView.zoomScale
        circle.position = point
        circle.isHidden = false
    }
}
