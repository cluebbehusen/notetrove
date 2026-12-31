import NotebookFormat
import NotebookRender
import UIKit

/// A shape above the pages while its size changes. Drawing the page for every movement would take too long.
final class ShapePreview {
    private let layer = CAShapeLayer()

    init(in parent: CALayer) {
        layer.actions = ["path", "strokeColor", "fillColor", "lineWidth"].reduce(into: [:]) { $0[$1] = NSNull() }
        layer.zPosition = 9
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.fillColor = nil
        parent.addSublayer(layer)
    }

    func show(_ shape: PageShape, on page: PageView) {
        var place = page.placeInContent
        layer.path = shape.path.copy(using: &place)
        layer.lineWidth = (shape.stroke?.width ?? 0) * page.placeScale
        layer.strokeColor = shape.stroke?.color(isDark: page.isDark)
        layer.lineDashPattern = shape.dashes.map { $0 * page.placeScale as NSNumber }
        layer.fillColor = shape.fillColor(isDark: page.isDark)
    }

    func hide() {
        layer.path = nil
    }
}
