import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import NotebookStore
import UIKit

/// Knows which strokes and shapes are selected, and changes them.
final class SelectionController {
    struct Selection {
        let page: PageView
        /// What someone has selected.
        let chosen: PageSelection
        /// Also what is inside of the selected shapes and moves with them.
        let all: PageSelection
        /// What is inside and doesn't belong to them. A copy next to its original would take the writing of both along
        /// otherwise, and a shape everything that it was put down on.
        let others: PageSelection
        /// In the coordinates of the page.
        let bounds: CGRect
        /// A shape or a connector that is selected alone. Only this one can be held at some places to change it.
        let item: PageItem?
        var shape: PageShape? { item?.shape }
        /// The outlines of selected shapes, which can line up with others. `nil` for writing and lines.
        let outline: PageRect?
        /// A locked item can only be unlocked.
        let isLocked: Bool
        /// What the bar above the selection needs to know.
        let style: SelectionStyle
        /// The state of the page for which the rest is right.
        let revision: Int
        let clock: VersionVector
    }

    /// Something that a touch can select.
    enum Target {
        case stroke(Stroke)
        case item(PageItem)

        var selection: PageSelection {
            switch self {
            case .stroke(let stroke): PageSelection(strokes: [stroke.id])
            case .item(let item): PageSelection(items: [item.id])
            }
        }
    }

    private static let longestDoubleTap = Duration.milliseconds(400)
    /// How far the pen can move, in points of the screen, and still have tapped.
    static let longestTap: CGFloat = 8
    private static let handleReach: CGFloat = 20

    unowned let pages: PagesController
    private let frame: SelectionFrame
    private(set) var selection: Selection?
    private(set) lazy var mover = SelectionMover(pages)
    private lazy var sizer = ShapeSizer(pages)
    private lazy var connectorSizer = ConnectorSizer(pages)
    private(set) lazy var labels = LabelEditor(pages)
    private var lastTap: (time: ContinuousClock.Instant, point: CGPoint)?

    init(_ pages: PagesController) {
        self.pages = pages
        frame = SelectionFrame(in: pages.content.layer)
        updateAppearance()
    }

    func updateAppearance() {
        frame.update(zoom: pages.scrollView.zoomScale, traits: pages.traitCollection)
        showFrame()
    }

    // MARK: Selecting

    /// What is under a point of the content: a stroke, or else a shape or a connector.
    func target(at point: CGPoint, includingStrokes: Bool = true) -> (page: PageView, target: Target)? {
        guard let place = pages.editablePage(at: point), place.view.bounds.contains(place.point) else { return nil }
        let point = PagePoint(place.point)
        let radius = Self.longestTap / pages.scrollView.zoomScale / place.view.placeScale
        let stroke = place.page.editableLayers.flatMap(\.strokes).last { stroke in
            includingStrokes
                && pages.traces.trace(of: stroke, on: place.view.page).isTouched(from: point, to: point, radius: radius)
        }
        if let stroke { return (place.view, .stroke(stroke)) }
        return place.page.item(at: point, radius: radius).map { (place.view, .item($0)) }
    }

    /// Selects what is under a point. Between the parts of a selection, it stays as it is. A second tap begins to type.
    func tap(at point: CGPoint, includingStrokes: Bool = true) {
        endTyping()
        let now = ContinuousClock.now
        let isSecond = lastTap.map { last in
            now - last.time < Self.longestDoubleTap
                && hypot(point.x - last.point.x, point.y - last.point.y) * pages.scrollView.zoomScale < 2
                    * Self.handleReach
        }
        lastTap = (now, point)
        if let (page, target) = target(at: point, includingStrokes: includingStrokes) {
            if isSecond == true, case .item(let item) = target, item.id == selection?.item?.id, item.canHaveText {
                return type()
            }
            select(target.selection, on: page)
        } else if !contains(point) {
            deselect()
        }
    }

    /// Someone does something else with the shape now, and needs it with its text.
    private func endTyping() {
        guard labels.isTyping else { return }
        labels.finish()
        refresh()
    }

    /// Lets someone type in the shape or on the connector that is selected.
    func type() {
        guard let selection, let item = selection.item, item.canHaveText else { return }
        labels.begin(item, on: selection.page)
        showFrame()
    }

    /// Selects these strokes and shapes as far as they are still on the page.
    func select(_ new: PageSelection, besides others: PageSelection = PageSelection(), on page: PageView) {
        labels.finish()
        guard let loaded = pages.session.pages[page.page]?.loaded else { return deselect() }
        let chosen = loaded.existing(new)
        guard let bounds = loaded.bounds(of: chosen) else { return deselect() }
        let all = loaded.includingContents(of: chosen).subtracting(others)
        let items = loaded.selectableItems.filter { chosen.items.contains($0.id) }
        let isLocked = items.contains(where: \.isLocked)
        selection = Selection(
            page: page,
            chosen: chosen,
            all: all,
            others: others,
            bounds: CGRect(bounds),
            item: chosen.strokes.isEmpty && items.count == 1 && !isLocked ? items.first : nil,
            outline: loaded.units(of: chosen).compactMap(\.outlineBounds).union,
            isLocked: isLocked,
            style: SelectionStyle(
                items: items,
                isAlone: chosen.strokes.isEmpty && items.count == 1,
                isLocked: isLocked,
                units: loaded.units(of: chosen).count,
                canGroup: loaded.canGroup(all)
            ),
            revision: loaded.revision,
            clock: loaded.page.clock
        )
        showFrame()
    }

    /// Selects these strokes and shapes, and nothing else belongs to them but what is in `all`. What hasn't belonged to
    /// them before still doesn't, because an undo can bring them back there.
    func select(
        _ new: PageSelection,
        onlyWith all: PageSelection,
        besides others: PageSelection = PageSelection(),
        on page: PageView
    ) {
        let inside = pages.session.pages[page.page]?.loaded?.includingContents(of: new)
        select(new, besides: others.union(inside?.subtracting(all) ?? PageSelection()), on: page)
    }

    func deselect() {
        labels.finish()
        guard selection != nil else { return }
        cancel()
        selection = nil
        showFrame()
    }

    func contains(_ point: CGPoint) -> Bool {
        guard let selection, !selection.isLocked else { return false }
        let point = selection.page.convert(point, from: pages.content)
        guard case .connector(let connector)? = selection.item else {
            return selection.bounds.insetBy(dx: -8, dy: -8).contains(point)
        }
        // The box around a diagonal line is mostly empty.
        let radius = 2 * Self.longestTap / pages.scrollView.zoomScale / selection.page.placeScale
        return ItemTrace(connector).isTouched(from: PagePoint(point), to: PagePoint(point), radius: radius)
    }

    // MARK: Holding

    /// Whether a touch at this point would move the selection or change its size.
    func canBeHeld(at point: CGPoint) -> Bool {
        contains(point) || handle(at: point) != nil || isStart(at: point) != nil
    }

    /// Which end of a selected connector is at a point, `nil` if none is.
    private func isStart(at point: CGPoint) -> Bool? {
        guard let selection, let connector = selection.item?.connector else { return nil }
        return SelectionFrame.isStart(
            of: connector,
            at: PagePoint(selection.page.convert(point, from: pages.content)),
            reach: Self.handleReach,
            scale: pages.scrollView.zoomScale * selection.page.placeScale
        )
    }

    private func handle(at point: CGPoint) -> ResizeHandle? {
        guard let selection, let shape = selection.shape else { return nil }
        return SelectionFrame.handle(
            of: shape,
            at: PagePoint(selection.page.convert(point, from: pages.content)),
            reach: Self.handleReach,
            scale: pages.scrollView.zoomScale * selection.page.placeScale
        )
    }

    var isHeld: Bool { mover.isMoving || sizer.isSizing || connectorSizer.isSizing }

    /// Returns `false` if there is nothing to hold at this point.
    func hold(at point: CGPoint) -> Bool {
        endTyping()
        guard let selection else { return false }
        if let handle = handle(at: point), let shape = selection.shape {
            sizer.begin(shape, with: selection.all, by: handle, on: selection.page, at: point)
        } else if let isStart = isStart(at: point), let connector = selection.item?.connector {
            connectorSizer.begin(connector, atStart: isStart, on: selection.page)
        } else if contains(point) {
            mover.begin(selection, at: point)
        } else {
            return false
        }
        pages.heldPage = selection.page.page
        showFrame()
        return true
    }

    func drag(to point: CGPoint) {
        if sizer.isSizing {
            sizer.drag(to: point)
        } else if connectorSizer.isSizing {
            connectorSizer.drag(to: point)
        } else {
            mover.drag(to: point)
        }
        showFrame()
    }

    func release() {
        guard let selection, isHeld else { return }
        pages.heldPage = nil
        let isCancelled = sizer.isCancelled || connectorSizer.isCancelled
        if let item = sizer.finish().map(PageItem.shape) ?? connectorSizer.finish().map(PageItem.connector) {
            if !isCancelled {
                change(selection.chosen, on: selection.page) { _ in [item] }
            }
            selection.page.hide(PageSelection()) { [sizer, connectorSizer] in
                sizer.hide()
                connectorSizer.hide()
            }
            select(selection.chosen, besides: selection.others, on: selection.page)
        } else {
            let result = mover.finish(selection)
            select(result.chosen, onlyWith: result.all, on: result.page)
        }
    }

    /// Everything goes back to where it was. What the pen does until it is lifted has no effect.
    func cancel() {
        guard isHeld else { return }
        mover.cancel()
        sizer.cancel()
        connectorSizer.cancel()
        release()
    }

    // MARK: Showing

    /// Follows changes of the page that come from somewhere else, such as undo.
    func refresh() {
        guard let selection, !labels.isTyping else { return }
        let loaded = pages.session.pages[selection.page.page]?.loaded
        if isHeld {
            // Someone can undo with the keyboard while the pen still holds the selection.
            if loaded?.revision != selection.revision { cancel() }
            return
        }
        guard pages.pageViews[selection.page.page] === selection.page, let loaded else { return deselect() }
        if loaded.revision != selection.revision || loaded.page.clock != selection.clock {
            select(selection.chosen, besides: selection.others, on: selection.page)
        } else {
            showFrame()
        }
    }

    func showFrame() {
        let isScrolling = pages.scrollView.isDragging || pages.scrollView.isDecelerating || pages.scrollView.isZooming
        var place: CGRect?
        if let selection {
            let zoom = pages.scrollView.zoomScale
            if let shape = sizer.shape ?? labels.item?.shape ?? selection.shape {
                frame.show(shape, on: selection.page, zoom: zoom, movedBy: mover.distance)
            } else if let connector = connectorSizer.connector ?? selection.item?.connector {
                frame.show(connector, on: selection.page, zoom: zoom, movedBy: mover.distance)
            } else {
                frame.show(around: selection.bounds, on: selection.page, movedBy: mover.distance)
            }
            if !isHeld, !isScrolling, !labels.isTyping {
                place = selection.page.convert(selection.bounds, to: pages.view)
            }
        } else {
            frame.hide()
        }
        if pages.editor.selection != place {
            pages.editor.selection = place
        }
        if pages.editor.selectionStyle != selection?.style {
            pages.editor.selectionStyle = selection?.style
        }
    }
}
