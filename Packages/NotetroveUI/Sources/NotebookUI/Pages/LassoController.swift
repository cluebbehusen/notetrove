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
        /// Where the selection goes if the pen is lifted now.
        var page: PageView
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
    /// Where the pen is on the screen while it moves the selection.
    private var penPosition: CGPoint?
    private let scroller: EdgeScroller

    init(_ pages: PagesController) {
        self.pages = pages
        scroller = EdgeScroller(pages.scrollView)
        for shape in [line, frame] {
            shape.actions = ["path": NSNull(), "position": NSNull(), "lineWidth": NSNull(), "strokeColor": NSNull()]
            shape.zPosition = 10
            pages.content.layer.addSublayer(shape)
        }
        floating.actions = ["position": NSNull(), "contents": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
        floating.zPosition = 9
        pages.content.layer.addSublayer(floating)
        updateAppearance()
        scroller.onScroll = { [weak self] in self?.followPen() }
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
        case .moved: drag == nil ? draw(points) : hold(at: points.last)
        case .ended: drag == nil ? finishDrawing() : finishMoving()
        case .cancelled:
            way = []
            line.path = nil
            cancelMoving()
        }
    }

    // MARK: Selecting

    /// The stroke that a tap at this point would select. `nil` over a selection, because a touch would move it.
    func preview(at point: CGPoint) -> (page: PageView, strokes: [Stroke])? {
        guard !isInSelection(point), let target = pages.editablePage(at: point) else { return nil }
        let point = PagePoint(x: target.point.x, y: target.point.y)
        return stroke(at: point, on: target.view, target.page).map { (target.view, [$0]) }
    }

    private func isInSelection(_ point: CGPoint) -> Bool {
        guard let selection else { return false }
        return selection.bounds.insetBy(dx: -8, dy: -8).contains(selection.page.convert(point, from: pages.content))
    }

    /// The topmost stroke at a point.
    private func stroke(at point: PagePoint, on page: PageView, _ loaded: LoadedPage) -> Stroke? {
        let radius = Self.longestTap / pages.scrollView.zoomScale / page.placeScale
        return loaded.editableLayers.flatMap(\.strokes).last {
            pages.traces.trace(of: $0, on: page.page).isTouched(from: point, to: point, radius: radius)
        }
    }

    private func begin(_ points: [CGPoint]) {
        guard let point = points.first else { return }
        if let selection, isInSelection(point) {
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
        if max(extent.width, extent.height) * pages.scrollView.zoomScale < Self.longestTap, let point = points.first {
            select(stroke(at: point, on: page, loaded).map { [$0.id] } ?? [], on: page)
        } else {
            let region = Region(lasso: points)
            let strokes = loaded.editableLayers.flatMap(\.strokes)
            select(
                Set(strokes.filter { pages.traces.trace(of: $0, on: page.page).isMostly(in: region) }.map(\.id)),
                on: page
            )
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
        guard let selection else { return }
        if drag != nil {
            // Someone can undo with the keyboard while the pen still holds the strokes.
            if pages.session.pages[selection.page.page]?.loaded?.revision != selection.revision { cancelMoving() }
            return
        }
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
        let new = Drag(start: point, page: selection.page)
        drag = new
        drawnPage = nil
        pages.heldPage = selection.page.page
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

    private func hold(at point: CGPoint?) {
        guard let point else { return }
        let position = pages.view.convert(point, from: pages.content)
        penPosition = position
        move(to: point)
        scroller.hold(at: position.y)
    }

    /// The pages have moved under the pen.
    private func followPen() {
        guard let penPosition else { return }
        move(to: pages.content.convert(penPosition, from: pages.view))
    }

    /// The middle of the selection is always on a page. Ink outside of one couldn't be seen or selected again.
    private func move(to point: CGPoint) {
        guard let selection, let old = drag else { return }
        let bounds = selection.page.convert(selection.bounds, to: pages.content)
        let middle = CGPoint(x: bounds.midX + point.x - old.start.x, y: bounds.midY + point.y - old.start.y)
        let target = pages.editablePage(at: middle)?.view ?? old.page
        let page = target.frame
        let distance = CGPoint(
            x: min(max(middle.x, page.minX), page.maxX) - bounds.midX,
            y: min(max(middle.y, page.minY), page.maxY) - bounds.midY
        )
        drag?.page = target
        floating.position.x += distance.x - old.distance.x
        floating.position.y += distance.y - old.distance.y
        frame.position = distance
        drag?.distance = distance
    }

    /// Everything goes back to where it was. What the pen does until it is lifted has no effect.
    private func cancelMoving() {
        guard drag != nil else { return }
        drag?.distance = .zero
        finishMoving()
    }

    private func finishMoving() {
        guard let selection, let drag else { return }
        self.drag = nil
        penPosition = nil
        scroller.stop()
        pages.heldPage = nil
        var (page, strokes) = (selection.page, selection.strokes)
        let place = place(of: selection, on: drag.page, movedBy: drag.distance)
        if drag.distance != .zero, staysInSight(selection, at: place, on: drag.page) {
            if drag.page === selection.page {
                change(selection) { [$0.moved(by: place)] }
            } else if let moved = transfer(selection, to: drag.page, at: place) {
                (page, strokes) = (drag.page, moved)
                selection.page.hide([])
            }
        }
        showAfterMoving(on: page)
        select(strokes, on: page)
    }

    /// The page shows the strokes at their new place in the same frame in which the floating ones disappear.
    private func showAfterMoving(on page: PageView) {
        page.hide([]) { [self] in
            guard drag == nil else { return }
            floating.isHidden = true
            floating.contents = nil
        }
    }

    /// Leads from where the strokes are on their page to where they were dragged on this or another one.
    ///
    /// They look the same as while they were dragged, also if the other page is shown smaller.
    private func place(of selection: Selection, on page: PageView, movedBy distance: CGPoint) -> PageTransform {
        let corner = selection.page.convert(CGPoint.zero, to: pages.content)
        let origin = page.convert(CGPoint(x: corner.x + distance.x, y: corner.y + distance.y), from: pages.content)
        let scale = selection.page.placeScale / page.placeScale
        return PageTransform(a: scale, b: 0, c: 0, d: scale, e: origin.x, f: origin.y)
    }

    /// Whether at least one stroke can still be seen on the page. The middle of a selection can be empty.
    private func staysInSight(_ selection: Selection, at place: PageTransform, on page: PageView) -> Bool {
        guard let loaded = pages.session.pages[selection.page.page]?.loaded else { return false }
        return loaded.editableLayers.flatMap(\.strokes).contains { stroke in
            guard selection.strokes.contains(stroke.id), let bounds = StrokeTrace(stroke).bounds else { return false }
            let corner = place.applied(to: PagePoint(x: bounds.x, y: bounds.y))
            let size = CGSize(width: bounds.width * place.a, height: bounds.height * place.d)
            return page.bounds.insetBy(dx: 4, dy: 4).intersects(
                CGRect(origin: CGPoint(x: corner.x, y: corner.y), size: size)
            )
        }
    }

    /// Moves the strokes to another page, and returns them. `nil` if that isn't possible.
    private func transfer(_ selection: Selection, to target: PageView, at place: PageTransform) -> Set<StrokeID>? {
        guard let source = pages.session.pages[selection.page.page]?.loaded,
            let page = pages.session.pages[target.page]?.loaded,
            let transfer = InkTransfer(
                of: selection.strokes,
                from: source,
                to: page,
                place: { $0.moved(by: place) }
            ),
            pages.session.perform(transfer.change)
        else { return nil }
        pages.show(selection.page.page)
        pages.show(target.page)
        return transfer.strokes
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

extension Stroke {
    fileprivate func moved(by place: PageTransform) -> Stroke {
        var stroke = self
        stroke.transform = stroke.transform.followed(by: place)
        return stroke
    }
}
