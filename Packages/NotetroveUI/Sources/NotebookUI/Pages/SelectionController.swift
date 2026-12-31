import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import NotebookStore
import UIKit

/// What someone can do with a selection.
enum SelectionAction {
    case delete
    case duplicate
    case recolor(UInt32)
}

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
        /// A shape that is selected alone. Its size can be changed.
        let shape: PageShape?
        /// The state of the page for which the rest is right.
        let revision: Int
        let clock: VersionVector
    }

    /// Something that a touch can select.
    enum Target {
        case stroke(Stroke)
        case shape(PageShape)

        var selection: PageSelection {
            switch self {
            case .stroke(let stroke): PageSelection(strokes: [stroke.id])
            case .shape(let shape): PageSelection(items: [shape.id])
            }
        }
    }

    /// How far the pen can move, in points of the screen, and still have tapped.
    static let longestTap: CGFloat = 8
    private static let handleReach: CGFloat = 20

    private unowned let pages: PagesController
    private let frame: SelectionFrame
    private(set) var selection: Selection?
    private(set) lazy var mover = SelectionMover(pages)
    private lazy var sizer = ShapeSizer(pages)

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

    /// What is under a point of the content: a stroke, or else a shape.
    func target(at point: CGPoint, includingStrokes: Bool = true) -> (page: PageView, target: Target)? {
        guard let place = pages.editablePage(at: point), place.view.bounds.contains(place.point) else { return nil }
        let point = PagePoint(place.point)
        let radius = Self.longestTap / pages.scrollView.zoomScale / place.view.placeScale
        let stroke = place.page.editableLayers.flatMap(\.strokes).last { stroke in
            includingStrokes
                && pages.traces.trace(of: stroke, on: place.view.page).isTouched(from: point, to: point, radius: radius)
        }
        if let stroke { return (place.view, .stroke(stroke)) }
        return place.page.shape(at: point, radius: radius).map { (place.view, .shape($0)) }
    }

    /// Selects what is under a point. Between the parts of a selection, it stays as it is.
    func tap(at point: CGPoint, includingStrokes: Bool = true) {
        if let (page, target) = target(at: point, includingStrokes: includingStrokes) {
            select(target.selection, on: page)
        } else if !contains(point) {
            deselect()
        }
    }

    /// Selects these strokes and shapes as far as they are still on the page.
    func select(_ new: PageSelection, besides others: PageSelection = PageSelection(), on page: PageView) {
        guard let loaded = pages.session.pages[page.page]?.loaded else { return deselect() }
        let chosen = loaded.existing(new)
        guard let bounds = loaded.bounds(of: chosen) else { return deselect() }
        let isShape = chosen.strokes.isEmpty && chosen.items.count == 1
        selection = Selection(
            page: page,
            chosen: chosen,
            all: loaded.includingContents(of: chosen).subtracting(others),
            others: others,
            bounds: CGRect(bounds),
            shape: isShape ? loaded.editableShapes.first { chosen.items.contains($0.id) } : nil,
            revision: loaded.revision,
            clock: loaded.page.clock
        )
        showFrame()
    }

    /// Selects these strokes and shapes, and nothing else belongs to them but what is in `all`.
    private func select(_ new: PageSelection, onlyWith all: PageSelection, on page: PageView) {
        let inside = pages.session.pages[page.page]?.loaded?.includingContents(of: new)
        select(new, besides: inside?.subtracting(all) ?? PageSelection(), on: page)
    }

    func deselect() {
        guard selection != nil else { return }
        cancel()
        selection = nil
        showFrame()
    }

    func contains(_ point: CGPoint) -> Bool {
        guard let selection else { return false }
        return selection.bounds.insetBy(dx: -8, dy: -8).contains(selection.page.convert(point, from: pages.content))
    }

    // MARK: Holding

    /// Whether a touch at this point would move the selection or change its size.
    func canBeHeld(at point: CGPoint) -> Bool {
        contains(point) || handle(at: point) != nil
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

    var isHeld: Bool { mover.isMoving || sizer.isSizing }

    /// Returns `false` if there is nothing to hold at this point.
    func hold(at point: CGPoint) -> Bool {
        guard let selection else { return false }
        if let handle = handle(at: point), let shape = selection.shape {
            sizer.begin(shape, by: handle, on: selection.page, at: point)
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
        } else {
            mover.drag(to: point)
        }
        showFrame()
    }

    func release() {
        guard let selection, isHeld else { return }
        pages.heldPage = nil
        let isCancelled = sizer.isCancelled
        if let shape = sizer.finish() {
            if !isCancelled {
                change(selection.chosen, on: selection.page, strokes: { [$0] }, shapes: { _ in [shape] })
            }
            selection.page.hide(PageSelection()) { [sizer] in sizer.hide() }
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
        release()
    }

    // MARK: Showing

    /// Follows changes of the page that come from somewhere else, such as undo.
    func refresh() {
        guard let selection else { return }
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
            if let shape = sizer.shape ?? selection.shape {
                frame.show(shape, on: selection.page, zoom: pages.scrollView.zoomScale, movedBy: mover.distance)
            } else {
                frame.show(around: selection.bounds, on: selection.page, movedBy: mover.distance)
            }
            if !isHeld, !isScrolling {
                place = selection.page.convert(selection.bounds, to: pages.view)
            }
        } else {
            frame.hide()
        }
        if pages.editor.selection != place {
            pages.editor.selection = place
        }
    }
}

// MARK: - Actions

extension SelectionController {
    func perform(_ action: SelectionAction) {
        guard let selection else { return }
        let page = selection.page
        switch action {
        case .delete: change(selection.all, on: page, strokes: { _ in [] }, shapes: { _ in [] })
        case .recolor(let color):
            let color = PageColor(rgba: color)
            change(
                selection.chosen,
                on: page,
                strokes: { [$0.colored(color)] },
                shapes: { [$0.colored(color)] }
            )
        case .duplicate:
            var (copies, all) = (PageSelection(), PageSelection())
            // At the edge of the page, the copy goes to the other side.
            let distance = PageTransform.translation(
                x: selection.bounds.midX + 14 < page.bounds.maxX ? 14 : -14,
                y: selection.bounds.midY + 14 < page.bounds.maxY ? 14 : -14
            )
            change(
                selection.all,
                on: page,
                strokes: { stroke in
                    let copy = stroke.copy(as: .random()).moved(by: distance)
                    all.strokes.insert(copy.id)
                    if selection.chosen.strokes.contains(stroke.id) { copies.strokes.insert(copy.id) }
                    return [stroke, copy]
                },
                shapes: { shape in
                    let copy = shape.copy(as: ItemID()).moved(by: distance)
                    all.items.insert(copy.id)
                    if selection.chosen.items.contains(shape.id) { copies.items.insert(copy.id) }
                    return [shape, copy]
                }
            )
            select(copies, onlyWith: all, on: page)
        }
        refresh()
    }

    /// Puts others in the place of these strokes and shapes, in one step.
    func change(
        _ selection: PageSelection,
        on page: PageView,
        strokes: (Stroke) -> [Stroke],
        shapes: (PageShape) -> [PageShape]
    ) {
        guard let loaded = pages.session.pages[page.page]?.loaded else { return }
        let changes = loaded.changes(of: selection, strokes: strokes, shapes: shapes)
        guard !changes.isEmpty else { return }
        pages.session.perform(.contents([page.page: changes]))
        pages.show(page.page)
    }
}

extension Stroke {
    fileprivate func colored(_ color: PageColor) -> Stroke {
        var stroke = self
        stroke.color = color
        return stroke
    }
}

extension PageShape {
    fileprivate func colored(_ color: PageColor) -> PageShape {
        var shape = self
        shape.stroke?.color = color
        return shape
    }
}
