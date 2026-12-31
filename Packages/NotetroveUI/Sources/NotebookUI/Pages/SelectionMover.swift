import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// Moves a selection over the pages while a pen or a finger holds it.
final class SelectionMover {
    private struct Drag {
        let id = UUID()
        let selection: SelectionController.Selection
        let start: CGPoint
        var distance = CGPoint.zero
        /// Where the selection goes if the pen is lifted now.
        var page: PageView
        /// Whether what the pen does has an effect.
        var isCancelled = false
    }

    private unowned let pages: PagesController
    private let floating: FloatingPicture
    private let guides: GuideLines
    private let followers: ItemPreview
    private var drag: Drag?
    /// Where the pen is on the screen.
    private var penPosition: CGPoint?
    private let scroller: EdgeScroller

    init(_ pages: PagesController) {
        self.pages = pages
        scroller = EdgeScroller(pages.scrollView, isCanvas: pages.board != nil)
        followers = ItemPreview(in: pages.content.layer)
        floating = FloatingPicture(in: pages.content.layer)
        guides = GuideLines(pages)
        scroller.onScroll = { [weak self] in self?.followPen() }
    }

    var isMoving: Bool { drag != nil }
    var distance: CGPoint { drag?.distance ?? .zero }

    func begin(_ selection: SelectionController.Selection, at point: CGPoint) {
        let new = Drag(selection: selection, start: point, page: selection.page)
        drag = new
        guard let loaded = pages.session.pages[selection.page.page]?.loaded else { return }
        let scale = pages.scrollView.zoomScale * pages.traitCollection.displayScale
        floating.show(selection.all, of: loaded, on: selection.page, scale: scale) { [self] in
            guard let drag, drag.id == new.id else { return }
            var hidden = selection.all
            hidden.items.formUnion(showFollowers(of: drag).map(\.id))
            selection.page.hide(hidden)
        }
    }

    func drag(to point: CGPoint) {
        let position = pages.view.convert(point, from: pages.content)
        penPosition = position
        move(to: point)
        scroller.hold(at: position)
    }

    /// The pages have moved under the pen.
    private func followPen() {
        guard let penPosition else { return }
        move(to: pages.content.convert(penPosition, from: pages.view))
        pages.selection.showFrame()
    }

    /// The middle of the selection is always on a page. Something outside of one couldn't be seen or selected again.
    private func move(to point: CGPoint) {
        guard let old = drag, !old.isCancelled else { return }
        let bounds = old.selection.bounds.applying(old.selection.page.placeInContent)
        let middle = CGPoint(x: bounds.midX + point.x - old.start.x, y: bounds.midY + point.y - old.start.y)
        let target = pages.editablePage(at: middle)?.view ?? old.page
        let page = target.frame
        var distance = CGPoint(
            x: min(max(middle.x, page.minX), page.maxX) - bounds.midX,
            y: min(max(middle.y, page.minY), page.maxY) - bounds.midY
        )
        if let outline = old.selection.outline {
            let snap = snap(of: outline, in: old.selection, on: target, movedBy: distance)
            distance = CGPoint(x: distance.x + snap.x, y: distance.y + snap.y)
        }
        drag?.page = target
        drag?.distance = distance
        floating.move(by: distance)
        // The page still shows the connectors before the picture is there.
        if floating.isShown, let drag { showFollowers(of: drag) }
    }

    /// How much further something has to move to line up with other shapes.
    private func snap(
        of outline: PageRect,
        in selection: SelectionController.Selection,
        on page: PageView,
        movedBy distance: CGPoint
    ) -> CGPoint {
        let place = place(of: selection, on: page, movedBy: distance)
        let corner = place.applied(to: PagePoint(x: outline.x, y: outline.y))
        let box = PageRect(x: corner.x, y: corner.y, width: outline.width * place.a, height: outline.height * place.d)
        let snap = guides.distance(for: box, on: page, besides: selection.all)
        return CGPoint(x: snap.x * page.placeScale, y: snap.y * page.placeScale)
    }

    /// Connectors to what is being moved keep up with it.
    @discardableResult
    private func showFollowers(of drag: Drag) -> [PageItem] {
        let page = drag.selection.page
        guard let loaded = pages.session.pages[page.page]?.loaded else { return [] }
        // They stay behind if the shape goes to another page.
        let isStaying = drag.page !== page
        let distance = PageTransform.translation(
            x: isStaying ? 0 : drag.distance.x / page.placeScale,
            y: isStaying ? 0 : drag.distance.y / page.placeScale
        )
        let nested = loaded.nestedIDs(of: drag.selection.all)
        let moved = loaded.editableItems.filter { drag.selection.all.items.contains($0.id) }
        let connectors = loaded.followers(of: moved.map { $0.moved(by: distance, with: nested) })
        followers.show(connectors, on: page)
        return connectors
    }

    func cancel() {
        drag?.distance = .zero
        drag?.isCancelled = true
    }

    /// Returns what is selected afterward.
    func finish(
        _ selection: SelectionController.Selection
    ) -> (page: PageView, chosen: PageSelection, all: PageSelection) {
        var result = (page: selection.page, chosen: selection.chosen, all: selection.all)
        guard let drag else { return result }
        self.drag = nil
        floating.stop()
        guides.hide()
        penPosition = nil
        scroller.stop()
        let place = place(of: selection, on: drag.page, movedBy: drag.distance)
        if drag.distance != .zero, staysInSight(selection, at: place, on: drag.page) {
            if drag.page === selection.page {
                pages.selection.move(selection.all, on: selection.page, by: place)
            } else if let transfer = transfer(selection, to: drag.page, at: place) {
                result = (drag.page, transfer.arrived(selection.chosen), transfer.arrived(selection.all))
                selection.page.hide(PageSelection())
            }
        }
        showAfterMoving(on: result.page)
        return result
    }

    /// The page shows the selection at its new place in the same frame in which the floating one disappears.
    private func showAfterMoving(on page: PageView) {
        page.hide(PageSelection()) { [self] in
            guard drag == nil else { return }
            floating.hide()
            followers.hide()
        }
    }

    /// Leads from where things are on their page to where they were dragged on this or another one.
    ///
    /// They look the same as while they were dragged, also if the other page is shown smaller.
    private func place(
        of selection: SelectionController.Selection,
        on page: PageView,
        movedBy distance: CGPoint
    ) -> PageTransform {
        let corner = selection.page.convert(CGPoint.zero, to: pages.content)
        let origin = page.convert(CGPoint(x: corner.x + distance.x, y: corner.y + distance.y), from: pages.content)
        let scale = selection.page.placeScale / page.placeScale
        return PageTransform(a: scale, b: 0, c: 0, d: scale, e: origin.x, f: origin.y)
    }

    /// Whether at least one part can still be seen on the page. The middle of a selection can be empty.
    private func staysInSight(
        _ selection: SelectionController.Selection,
        at place: PageTransform,
        on page: PageView
    ) -> Bool {
        guard let loaded = pages.session.pages[selection.page.page]?.loaded else { return false }
        return loaded.visibleBoxes(of: selection.chosen).contains { box in
            let corner = place.applied(to: PagePoint(x: box.x, y: box.y))
            let size = CGSize(width: box.width * place.a, height: box.height * place.d)
            return page.bounds.insetBy(dx: 4, dy: 4).intersects(CGRect(origin: CGPoint(corner), size: size))
        }
    }

    /// Moves everything to another page. `nil` if that isn't possible.
    private func transfer(
        _ selection: SelectionController.Selection,
        to target: PageView,
        at place: PageTransform
    ) -> PageTransfer? {
        guard let source = pages.session.pages[selection.page.page]?.loaded,
            let page = pages.session.pages[target.page]?.loaded,
            let transfer = PageTransfer(of: selection.all, from: source, to: page, place: place),
            pages.session.perform(transfer.change)
        else { return nil }
        pages.show(selection.page.page)
        pages.show(target.page)
        return transfer
    }
}
