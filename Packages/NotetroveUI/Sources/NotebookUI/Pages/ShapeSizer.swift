import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// Changes the size of a shape while a pen or a finger holds one of its handles.
final class ShapeSizer {
    private struct Drag {
        let original: PageShape
        let handle: ResizeHandle
        let page: PageView
        /// From the pen to the handle. A handle is rarely touched exactly in its middle.
        let offset: PagePoint
        /// The shape and what is inside.
        let all: PageSelection
        var isCancelled = false
    }

    private unowned let pages: PagesController
    private let preview: ItemPreview
    private let guides: GuideLines
    private var drag: Drag?
    /// The shape in the size that it has now.
    private(set) var shape: PageShape?

    init(_ pages: PagesController) {
        self.pages = pages
        preview = ItemPreview(in: pages.content.layer)
        guides = GuideLines(pages)
    }

    var isSizing: Bool { drag != nil }
    var isCancelled: Bool { drag?.isCancelled == true }

    func begin(
        _ shape: PageShape,
        with all: PageSelection,
        by handle: ResizeHandle,
        on page: PageView,
        at point: CGPoint
    ) {
        let pen = PagePoint(page.convert(point, from: pages.content))
        drag = Drag(original: shape, handle: handle, page: page, offset: shape.place(of: handle) - pen, all: all)
        self.shape = shape
        let items = [.shape(shape)] + followers(of: shape, on: page)
        preview.show(items, on: page, isSheer: true)
        page.hide(PageSelection(items: Set(items.map(\.id))))
    }

    func drag(to point: CGPoint) {
        guard let drag, !drag.isCancelled else { return }
        let area = drag.page.bounds
        let pen = drag.page.convert(point, from: pages.content)
        var goal =
            PagePoint(x: min(max(pen.x, area.minX), area.maxX), y: min(max(pen.y, area.minY), area.maxY)) + drag.offset
        // The sides of a turned shape don't line up with anything.
        if drag.original.rotation == 0 {
            let position = drag.handle.position
            let axes = [position.x == 0.5 ? nil : ShapeAxis.horizontal, position.y == 0.5 ? nil : .vertical]
            let box = PageRect(x: goal.x, y: goal.y, width: 0, height: 0)
            goal = goal + guides.distance(for: box, on: drag.page, besides: drag.all, along: axes.compactMap(\.self))
        }
        // A text that no longer fits keeps the shape from getting smaller.
        let side: ResizeHandle = drag.handle.position.y == 0 ? .top : .bottom
        let size = drag.original.resized(moving: drag.handle, to: goal)
        guard size.canHold(drag.original.label) else { return }
        let new = size.labeled(drag.original.label, moving: side)
        shape = new
        preview.show([.shape(new)] + followers(of: new, on: drag.page), on: drag.page, isSheer: true)
    }

    private func followers(of shape: PageShape, on page: PageView) -> [PageItem] {
        let loaded = pages.session.pages[page.page]?.loaded
        return loaded?.followers(of: [.shape(shape)]) ?? []
    }

    func cancel() {
        drag?.isCancelled = true
        shape = drag?.original
    }

    /// The shape in its new size. It stays on the screen until the page shows it. `nil` if nothing was held.
    func finish() -> PageShape? {
        defer {
            drag = nil
            shape = nil
            guides.hide()
        }
        return drag == nil ? nil : shape
    }

    func hide() {
        guard drag == nil else { return }
        preview.hide()
    }
}
