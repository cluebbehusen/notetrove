import NotebookEditing
import NotebookFormat
import NotebookGeometry
import SwiftUI
import UIKit

/// Shows what the eraser or the lasso would do if the Pencil touched the page now. It never changes anything.
///
/// PencilKit shows the tip of its own pens.
final class HoverController: NSObject {
    /// How far a mark reaches beyond its stroke, in points of the screen.
    private static let margin: CGFloat = 2.5

    private unowned let pages: PagesController
    private let mark = CAShapeLayer()
    private let pencil = UIHoverGestureRecognizer()
    private let pointer = UIHoverGestureRecognizer()
    /// Where the tip is, among all pages. `nil` while nothing hovers.
    private var tip: CGPoint?
    /// The strokes that are marked, in the order of the page.
    private(set) var strokes: [Stroke] = []

    init(_ pages: PagesController) {
        self.pages = pages
        super.init()
        mark.actions = ["path": NSNull(), "fillColor": NSNull(), "hidden": NSNull()]
        mark.zPosition = 8
        pages.content.layer.addSublayer(mark)
        for (recognizer, type) in [(pencil, UITouch.TouchType.pencil), (pointer, .indirectPointer)] {
            recognizer.allowedTouchTypes = [type.rawValue as NSNumber]
            recognizer.delegate = pages
            recognizer.addTarget(self, action: #selector(hover))
            pages.scrollView.addGestureRecognizer(recognizer)
        }
    }

    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
        let isWanted = recognizer === pointer || UIPencilInteraction.prefersHoverToolPreview
        guard isWanted, recognizer.state == .began || recognizer.state == .changed else { return hide() }
        show(at: recognizer.location(in: pages.content))
    }

    /// `point` is a position among all pages.
    func show(at point: CGPoint) {
        guard !pages.session.isPenDown, pages.editor.palette == nil else { return hide() }
        tip = point
        var found: (page: PageView, strokes: [Stroke])?
        if pages.tools.tool == .eraser {
            found = pages.eraser.preview(at: point)
        } else {
            pages.eraser.hidePreview()
        }
        if pages.tools.tool == .lasso {
            found = pages.lasso.preview(at: point)
        }
        guard let found, !found.strokes.isEmpty else { return showMark(on: [], of: nil) }
        showMark(on: found.strokes, of: found.page)
    }

    /// The page or the tool can change under a tip that doesn't move.
    func refresh() {
        guard let tip else { return }
        showMark(on: [], of: nil)
        show(at: tip)
    }

    func hide() {
        tip = nil
        pages.eraser.hidePreview()
        showMark(on: [], of: nil)
    }

    private func showMark(on strokes: [Stroke], of page: PageView?) {
        guard strokes != self.strokes else { return }
        self.strokes = strokes
        guard let page else {
            mark.path = nil
            return
        }
        let color = pages.tools.tool == .eraser ? Theme.margin : Theme.accent
        mark.fillColor = UIColor(color).resolvedColor(with: pages.traitCollection).withAlphaComponent(0.25).cgColor
        let margin = Self.margin / pages.scrollView.zoomScale / page.placeScale
        let path = CGMutablePath()
        for stroke in strokes {
            path.addPath(Self.outline(of: pages.traces.trace(of: stroke, on: page.page), margin: margin))
        }
        let origin = page.convert(CGPoint.zero, to: pages.content)
        var place = CGAffineTransform(a: page.placeScale, b: 0, c: 0, d: page.placeScale, tx: origin.x, ty: origin.y)
        mark.path = path.copy(using: &place)
    }

    private static func outline(of trace: StrokeTrace, margin: CGFloat) -> CGPath {
        let path = CGMutablePath()
        var last: PagePoint?
        for line in trace.lines {
            if line.start != last {
                path.move(to: CGPoint(x: line.start.x, y: line.start.y))
            }
            path.addLine(to: CGPoint(x: line.end.x, y: line.end.y))
            last = line.end
        }
        let radius = trace.lines.reduce(0) { max($0, $1.radius) }
        return path.copy(strokingWithWidth: 2 * (radius + margin), lineCap: .round, lineJoin: .round, miterLimit: 1)
    }
}
