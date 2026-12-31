import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import SwiftUI
import UIKit

/// Lets something snap to places next to other shapes while it moves, and shows why.
final class GuideLines {
    /// In points of the screen.
    private static let reach: CGFloat = 6

    private unowned let pages: PagesController
    private let layer = CAShapeLayer()
    private lazy var feedback = UICanvasFeedbackGenerator(view: pages.view)
    /// For the page that was asked for last. Its other shapes don't change while something is dragged.
    private var known: (page: PageID, guides: Guides)?
    private var last = Guides.Snap()

    init(_ pages: PagesController) {
        self.pages = pages
        layer.actions = ["path": NSNull(), "lineWidth": NSNull(), "strokeColor": NSNull()]
        layer.zPosition = 10
        pages.content.layer.addSublayer(layer)
    }

    /// How far a box on a page has to move. Nothing if it is turned off, or if a second finger is on the screen.
    func distance(
        for box: PageRect,
        on page: PageView,
        besides selection: PageSelection,
        along axes: [ShapeAxis] = ShapeAxis.allCases
    ) -> PagePoint {
        guard pages.settings.snapsToShapes, pages.touches.count < 2,
            let loaded = pages.session.pages[page.page]?.loaded
        else {
            show(Guides.Snap(), on: page)
            return PagePoint(x: 0, y: 0)
        }
        if known?.page != page.page { known = (page.page, loaded.guides(besides: selection)) }
        let reach = Self.reach / pages.scrollView.zoomScale / page.placeScale
        let snap = known?.guides.snap(box, reach: reach, along: axes) ?? Guides.Snap()
        show(snap, on: page)
        return snap.distance
    }

    private func show(_ snap: Guides.Snap, on page: PageView) {
        let path = CGMutablePath()
        for line in snap.lines {
            path.move(to: CGPoint(line.start))
            path.addLine(to: CGPoint(line.end))
        }
        var place = page.placeInContent
        layer.path = path.copy(using: &place)
        layer.strokeColor = UIColor(Theme.margin).resolvedColor(with: pages.traitCollection).cgColor
        layer.lineWidth = 1.5 / pages.scrollView.zoomScale
        let places = Set(snap.lines.map(\.start))
        if let line = snap.lines.first, places.isDisjoint(with: last.lines.map(\.start)) {
            let point = CGPoint(line.start).applying(place)
            feedback.alignmentOccurred(at: pages.view.convert(point, from: pages.content))
        }
        last = snap
    }

    func hide() {
        layer.path = nil
        known = nil
        last = Guides.Snap()
    }
}
