import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import SwiftUI
import UIKit

/// What someone can do with selected strokes.
enum SelectionAction {
    case delete
    case duplicate
    case recolor(UInt32)
}

/// Selects strokes inside a line that is drawn around them, and moves them.
final class LassoController {
    private struct Selection {
        let page: PageView
        let strokes: Set<StrokeID>
        /// In the coordinates of the page.
        let bounds: CGRect
        /// The state of the page for which the bounds are right.
        let revision: Int
        let clock: VersionVector
    }

    private struct Drag {
        let id = UUID()
        let start: CGPoint
        var distance = CGPoint.zero
    }

    /// How far the pen can move, in points of the screen, and still have tapped.
    private static let longestTap: CGFloat = 8

    private unowned let pages: PagesController
    private let line = CAShapeLayer()
    private let frame = CAShapeLayer()
    /// The selected strokes while they are being moved.
    private let floating = CALayer()
    private var way: [CGPoint] = []
    private var drawnPage: PageView?
    private var selection: Selection?
    private var drag: Drag?

    init(_ pages: PagesController) {
        self.pages = pages
        for shape in [line, frame] {
            shape.actions = ["path": NSNull(), "position": NSNull(), "lineWidth": NSNull(), "strokeColor": NSNull()]
            shape.zPosition = 10
            pages.content.layer.addSublayer(shape)
        }
        floating.actions = ["position": NSNull(), "contents": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
        floating.zPosition = 9
        pages.content.layer.addSublayer(floating)
        updateAppearance()
    }

    /// Lines keep their width on the screen, whatever the zoom.
    func updateAppearance() {
        let zoom = pages.scrollView.zoomScale
        let color = UIColor(Theme.accent).resolvedColor(with: pages.traitCollection)
        for shape in [line, frame] {
            shape.fillColor = color.withAlphaComponent(0.07).cgColor
            shape.strokeColor = color.cgColor
            shape.lineWidth = 1.5 / zoom
            shape.lineDashPattern = [6 / zoom, 4 / zoom].map { $0 as NSNumber }
        }
    }

    func pen(_ phase: PenGesture.Phase, _ points: [CGPoint]) {
        switch phase {
        case .began: begin(points)
        case .moved: drag == nil ? draw(points) : move(to: points.last)
        case .ended: drag == nil ? finishDrawing() : finishMoving()
        case .cancelled:
            way = []
            line.path = nil
            drag?.distance = .zero
            if drag != nil { finishMoving() }
        }
    }

    // MARK: Selecting

    private func begin(_ points: [CGPoint]) {
        guard let point = points.first else { return }
        if let selection,
            selection.bounds.insetBy(dx: -8, dy: -8).contains(selection.page.convert(point, from: pages.content))
        {
            beginMoving(selection, at: point)
            return
        }
        deselect()
        updateAppearance()
        drawnPage = pages.editablePage(at: point)?.view
        way = [point]
    }

    private func draw(_ points: [CGPoint]) {
        guard drawnPage != nil else { return }
        way += points
        let path = CGMutablePath()
        path.addLines(between: way)
        line.path = path
    }

    private func finishDrawing() {
        defer {
            way = []
            line.path = nil
        }
        guard let page = drawnPage, let loaded = pages.session.pages[page.page]?.loaded else { return }
        let points = way.map { point in
            let local = page.convert(point, from: pages.content)
            return PagePoint(x: local.x, y: local.y)
        }
        let extent = way.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        let strokes = loaded.editableLayers.flatMap(\.strokes)
        if max(extent.width, extent.height) * pages.scrollView.zoomScale < Self.longestTap, let point = points.first {
            // A tap selects the topmost stroke under it.
            let radius = Self.longestTap / pages.scrollView.zoomScale / page.placeScale
            let touched = strokes.last { StrokeTrace($0).isTouched(from: point, to: point, radius: radius) }
            select(touched.map { [$0.id] } ?? [], on: page)
        } else {
            let region = Region(lasso: points)
            select(Set(strokes.filter { StrokeTrace($0).isMostly(in: region) }.map(\.id)), on: page)
        }
    }

    /// Selects these strokes as far as they are still on the page.
    private func select(_ strokes: Set<StrokeID>, on page: PageView) {
        guard let loaded = pages.session.pages[page.page]?.loaded else { return deselect() }
        let selected = loaded.editableLayers.flatMap(\.strokes).filter { strokes.contains($0.id) }
        let bounds = selected.compactMap { StrokeTrace($0).bounds }.reduce(CGRect.null) {
            $0.union(CGRect(x: $1.x, y: $1.y, width: $1.width, height: $1.height))
        }
        guard !bounds.isNull else { return deselect() }
        selection = Selection(
            page: page,
            strokes: Set(selected.map(\.id)),
            bounds: bounds,
            revision: loaded.revision,
            clock: loaded.page.clock
        )
        showFrame()
    }

    func deselect() {
        guard selection != nil else { return }
        selection = nil
        showFrame()
    }

    /// Follows changes of the page that come from somewhere else, such as undo.
    func refresh() {
        guard let selection, drag == nil else { return }
        guard pages.pageViews[selection.page.page] === selection.page,
            let loaded = pages.session.pages[selection.page.page]?.loaded
        else { return deselect() }
        if loaded.revision != selection.revision || loaded.page.clock != selection.clock {
            select(selection.strokes, on: selection.page)
        } else {
            showFrame()
        }
    }

    private func showFrame() {
        let isMoving = pages.scrollView.isDragging || pages.scrollView.isDecelerating || pages.scrollView.isZooming
        var place: CGRect?
        if let selection {
            let bounds = selection.page.convert(selection.bounds.insetBy(dx: -6, dy: -6), to: pages.content)
            frame.path = CGPath(roundedRect: bounds, cornerWidth: 6, cornerHeight: 6, transform: nil)
            frame.position = drag?.distance ?? .zero
            if drag == nil, !isMoving {
                place = selection.page.convert(selection.bounds, to: pages.view)
            }
        } else {
            frame.path = nil
        }
        if pages.editor.selection != place {
            pages.editor.selection = place
        }
    }

    // MARK: Moving

    private func beginMoving(_ selection: Selection, at point: CGPoint) {
        let new = Drag(start: point)
        drag = new
        showFrame()
        guard let loaded = pages.session.pages[selection.page.page]?.loaded else { return }
        let others = Set(loaded.layers.flatMap(\.strokes).map(\.id)).subtracting(selection.strokes)
        let bounds = selection.bounds.insetBy(dx: -4, dy: -4)
        let scale = pages.scrollView.zoomScale * pages.traitCollection.displayScale
        let isDark = selection.page.isDark
        Task {
            let ink = InkPicture(loaded.contents, hiding: others)
            let image = await ink.image(of: bounds, scale: scale, isDark: isDark)
            guard let drag, drag.id == new.id else { return }
            floating.contents = image
            floating.frame = selection.page.convert(bounds, to: pages.content)
                .offsetBy(dx: drag.distance.x, dy: drag.distance.y)
            floating.isHidden = false
            selection.page.hide(selection.strokes)
        }
    }

    /// The middle of the selection stays on its page. Ink outside of it couldn't be seen or selected again.
    private func move(to point: CGPoint?) {
        guard let point, let selection, let old = drag else { return }
        let page = selection.page.frame
        let bounds = selection.page.convert(selection.bounds, to: pages.content)
        let distance = CGPoint(
            x: min(max(point.x - old.start.x, page.minX - bounds.midX), page.maxX - bounds.midX),
            y: min(max(point.y - old.start.y, page.minY - bounds.midY), page.maxY - bounds.midY)
        )
        floating.position.x += distance.x - old.distance.x
        floating.position.y += distance.y - old.distance.y
        frame.position = distance
        drag?.distance = distance
    }

    private func finishMoving() {
        guard let selection, let distance = drag?.distance else { return }
        drag = nil
        if distance != .zero {
            let scale = selection.page.placeScale
            change(selection) { stroke in
                var stroke = stroke
                let move = PageTransform.translation(x: distance.x / scale, y: distance.y / scale)
                stroke.transform = stroke.transform.followed(by: move)
                return [stroke]
            }
        }
        // The page shows the strokes at their new place in the same frame in which the floating ones disappear.
        selection.page.hide([]) { [self] in
            guard drag == nil else { return }
            floating.isHidden = true
            floating.contents = nil
        }
        select(selection.strokes, on: selection.page)
    }

    // MARK: Actions

    func perform(_ action: SelectionAction) {
        guard let selection else { return }
        switch action {
        case .delete: change(selection) { _ in [] }
        case .recolor(let color):
            change(selection) { stroke in
                var stroke = stroke
                stroke.color = PageColor(rgba: color)
                return [stroke]
            }
        case .duplicate:
            var copies: Set<StrokeID> = []
            // At the edge of the page, the copy goes to the other side.
            let page = selection.page.bounds
            let distance = PageTransform.translation(
                x: selection.bounds.midX + 14 < page.maxX ? 14 : -14,
                y: selection.bounds.midY + 14 < page.maxY ? 14 : -14
            )
            change(selection) { stroke in
                var copy = stroke.copy(as: .random())
                copy.transform = copy.transform.followed(by: distance)
                copies.insert(copy.id)
                return [stroke, copy]
            }
            select(copies, on: selection.page)
        }
        refresh()
    }

    /// Puts other strokes in the place of the selected ones.
    private func change(_ selection: Selection, _ replace: (Stroke) -> [Stroke]) {
        guard let loaded = pages.session.pages[selection.page.page]?.loaded else { return }
        let changes = loaded.editableLayers.compactMap { layer in
            let strokes = layer.strokes.filter { selection.strokes.contains($0.id) }
            let replacements = Dictionary(uniqueKeysWithValues: strokes.map { ($0.id, replace($0)) })
            return InkChange.replacing(replacements, in: layer)
        }
        pages.session.perform(.ink(selection.page.page, changes))
        pages.show(selection.page.page)
    }
}
