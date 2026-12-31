import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import SwiftUI
import UIKit

/// Selects what is inside of a line that is drawn around it.
final class LassoController {
    /// A selection can be moved by a little, so less movement than usual is a tap on it.
    private static let steadiest: CGFloat = 3

    private unowned let pages: PagesController
    private let line = CAShapeLayer()
    private var way: [CGPoint] = []
    private var drawnPage: PageView?

    init(_ pages: PagesController) {
        self.pages = pages
        line.actions = ["path": NSNull(), "lineWidth": NSNull(), "strokeColor": NSNull()]
        line.zPosition = 10
        pages.content.layer.addSublayer(line)
    }

    func pen(_ phase: PenGesture.Phase, _ points: [CGPoint]) {
        switch phase {
        case .began:
            guard let point = points.first else { return }
            way = [point]
            guard !pages.selection.hold(at: point) else { return }
            pages.selection.deselect()
            line.style(
                as: UIColor(Theme.accent).resolvedColor(with: pages.traitCollection),
                zoom: pages.scrollView.zoomScale
            )
            drawnPage = pages.editablePage(at: point)?.view
        case .moved:
            way += points
            if pages.selection.isHeld {
                if let point = points.last, !hasStayed(within: Self.steadiest) { pages.selection.drag(to: point) }
            } else if drawnPage != nil {
                let path = CGMutablePath()
                path.addLines(between: way)
                line.path = path
            }
        case .ended:
            finish()
            end()
        case .cancelled:
            pages.selection.cancel()
            end()
        }
    }

    private func end() {
        way = []
        drawnPage = nil
        line.path = nil
    }

    /// Whether the pen has moved less than this since it touched the page, in points of the screen.
    private func hasStayed(within distance: CGFloat) -> Bool {
        let extent = way.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        return max(extent.width, extent.height) * pages.scrollView.zoomScale < distance
    }

    private func finish() {
        guard let start = way.first else { return }
        if pages.selection.isHeld {
            pages.selection.release()
            if hasStayed(within: Self.steadiest) { pages.selection.tap(at: start) }
        } else if hasStayed(within: SelectionController.longestTap) {
            pages.selection.tap(at: start)
        } else if let page = drawnPage, let loaded = pages.session.pages[page.page]?.loaded {
            let region = Region(lasso: way.map { PagePoint(page.convert($0, from: pages.content)) })
            let strokes = loaded.editableLayers.flatMap(\.strokes).filter { stroke in
                pages.traces.trace(of: stroke, on: page.page).isMostly(in: region)
            }
            let items = loaded.editableItems.filter { $0.trace?.isMostly(in: region) == true }
            pages.selection.select(
                PageSelection(strokes: Set(strokes.map(\.id)), items: Set(items.map(\.id))),
                on: page
            )
        }
    }

    /// What a tap at this point would select. `nil` over a selection, because a touch would move it.
    func preview(at point: CGPoint) -> (page: PageView, target: SelectionController.Target)? {
        pages.selection.canBeHeld(at: point) ? nil : pages.selection.target(at: point)
    }
}
