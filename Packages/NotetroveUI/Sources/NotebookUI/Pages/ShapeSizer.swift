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
        var isCancelled = false
    }

    private unowned let pages: PagesController
    private let preview: ItemPreview
    private var drag: Drag?
    /// The shape in the size that it has now.
    private(set) var shape: PageShape?

    init(_ pages: PagesController) {
        self.pages = pages
        preview = ItemPreview(in: pages.content.layer)
    }

    var isSizing: Bool { drag != nil }
    var isCancelled: Bool { drag?.isCancelled == true }

    func begin(_ shape: PageShape, by handle: ResizeHandle, on page: PageView, at point: CGPoint) {
        let pen = PagePoint(page.convert(point, from: pages.content))
        drag = Drag(original: shape, handle: handle, page: page, offset: shape.place(of: handle) - pen)
        self.shape = shape
        let items = [.shape(shape)] + followers(of: shape, on: page)
        preview.show(items, on: page)
        page.hide(PageSelection(items: Set(items.map(\.id))))
    }

    func drag(to point: CGPoint) {
        guard let drag, !drag.isCancelled else { return }
        let area = drag.page.bounds
        let pen = drag.page.convert(point, from: pages.content)
        let goal = PagePoint(x: min(max(pen.x, 0), area.maxX), y: min(max(pen.y, 0), area.maxY)) + drag.offset
        let new = drag.original.resized(moving: drag.handle, to: goal)
        shape = new
        preview.show([.shape(new)] + followers(of: new, on: drag.page), on: drag.page)
    }

    private func followers(of shape: PageShape, on page: PageView) -> [PageItem] {
        let loaded = pages.session.pages[page.page]?.loaded
        return loaded?.followers(of: [shape], besides: PageSelection()).map(PageItem.connector) ?? []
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
        }
        return drag == nil ? nil : shape
    }

    func hide() {
        guard drag == nil else { return }
        preview.hide()
    }
}
