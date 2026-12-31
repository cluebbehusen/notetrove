import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// Moves one end of a connector while a pen or a finger holds it.
final class ConnectorSizer {
    private struct Drag {
        let original: PageConnector
        let isStart: Bool
        let page: PageView
        var isCancelled = false
    }

    private unowned let pages: PagesController
    private let preview: ItemPreview
    private let mark: ConnectionMark
    private var drag: Drag?
    /// The connector as it is now.
    private(set) var connector: PageConnector?

    init(_ pages: PagesController) {
        self.pages = pages
        preview = ItemPreview(in: pages.content.layer)
        mark = ConnectionMark(pages)
    }

    var isSizing: Bool { drag != nil }
    var isCancelled: Bool { drag?.isCancelled == true }

    func begin(_ connector: PageConnector, atStart isStart: Bool, on page: PageView) {
        drag = Drag(original: connector, isStart: isStart, page: page)
        self.connector = connector
        preview.show([.connector(connector)], on: page)
        page.hide(PageSelection(items: [connector.id]))
    }

    func drag(to point: CGPoint) {
        guard let drag, !drag.isCancelled, let loaded = pages.session.pages[drag.page.page]?.loaded else { return }
        let area = drag.page.bounds
        let pen = drag.page.convert(point, from: pages.content)
        let goal = PagePoint(x: min(max(pen.x, area.minX), area.maxX), y: min(max(pen.y, area.minY), area.maxY))
        let points = drag.original.path.points
        let other = drag.isStart ? points[points.count - 1] : points[0]
        let otherEnd = drag.isStart ? drag.original.to : drag.original.from
        let end = mark.end(at: goal, from: other, besides: otherEnd, on: drag.page)
        var new = drag.original
        if drag.isStart { new.from = end } else { new.to = end }
        new = new.routed(among: loaded.shapes)
        connector = new
        preview.show([.connector(new)], on: drag.page)
    }

    func cancel() {
        drag?.isCancelled = true
        connector = drag?.original
        mark.hide()
    }

    /// The connector with its new end. It stays on the screen until the page shows it. `nil` if nothing was held.
    func finish() -> PageConnector? {
        defer {
            drag = nil
            connector = nil
            mark.hide()
        }
        return drag == nil ? nil : connector
    }

    func hide() {
        guard drag == nil else { return }
        preview.hide()
    }
}
