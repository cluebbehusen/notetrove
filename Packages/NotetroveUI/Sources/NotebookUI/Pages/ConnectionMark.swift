import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import SwiftUI
import UIKit

/// Finds the shape that the end of a connector attaches to, and shows it before the pen is lifted.
final class ConnectionMark {
    /// How near an outline a line has to end, in points of the screen.
    private static let reach: CGFloat = 16

    private unowned let pages: PagesController
    private let outline = CAShapeLayer()
    private let dot = CAShapeLayer()
    private lazy var feedback = UICanvasFeedbackGenerator(view: pages.view)
    private var known: (item: ItemID, position: PagePoint)?

    init(_ pages: PagesController) {
        self.pages = pages
        for layer in [outline, dot] {
            layer.actions = ["path": NSNull(), "strokeColor": NSNull(), "lineWidth": NSNull()]
            layer.zPosition = 10
            pages.content.layer.addSublayer(layer)
        }
        outline.fillColor = nil
        outline.lineJoin = .round
        dot.lineWidth = 0
    }

    /// The end of a line that comes from `other` and is held at a point of the page. Both ends can't be at the same
    /// place of a shape, because nobody could see the line then.
    func end(
        at point: PagePoint,
        from other: PagePoint,
        besides otherEnd: PageConnector.End?,
        on page: PageView,
        showing isShown: Bool = true
    ) -> PageConnector.End {
        let loaded = pages.session.pages[page.page]?.loaded
        let reach = Self.reach / pages.scrollView.zoomScale / page.placeScale
        guard let found = loaded?.attachment(near: point, from: other, reach: reach),
            otherEnd != .attached(found.shape.id, at: found.point.position)
        else {
            if isShown { hide() }
            return .free(point)
        }
        if isShown { show(found.shape, found.point, on: page) }
        return .attached(found.shape.id, at: found.point.position)
    }

    private func show(_ shape: PageShape, _ point: AttachmentPoint, on page: PageView) {
        let zoom = pages.scrollView.zoomScale
        let color = UIColor(Theme.accent).resolvedColor(with: pages.traitCollection)
        var place = page.placeInContent
        outline.path = shape.path.copy(using: &place)
        outline.strokeColor = color.withAlphaComponent(0.5).cgColor
        outline.lineWidth = (shape.stroke?.width ?? 0) * page.placeScale + 5 / zoom
        let center = CGPoint(point.point).applying(place)
        let radius = 5 / zoom
        dot.path = CGPath(
            ellipseIn: CGRect(origin: center, size: .zero).insetBy(dx: -radius, dy: -radius),
            transform: nil
        )
        dot.fillColor = color.cgColor
        if known?.item != shape.id || known?.position != point.position {
            // Sliding along an outline would be felt all the time otherwise.
            if known?.item != shape.id {
                feedback.alignmentOccurred(at: pages.view.convert(center, from: pages.content))
            }
            known = (shape.id, point.position)
        }
    }

    func hide() {
        known = nil
        outline.path = nil
        dot.path = nil
    }
}
