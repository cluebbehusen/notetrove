import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// Shapes and connectors above the pages while they change. Drawing the page for every movement would take too long.
final class ItemPreview {
    private let parent: CALayer
    private var layers: [CAShapeLayer] = []

    init(in parent: CALayer) {
        self.parent = parent
    }

    func show(_ items: [PageItem], on page: PageView) {
        let marks = items.flatMap { Mark.marks(of: $0, isDark: page.isDark) }
        while layers.count < marks.count {
            layers.append(addLayer())
        }
        var place = page.placeInContent
        for (index, layer) in layers.enumerated() {
            let mark = marks.indices.contains(index) ? marks[index] : nil
            layer.path = mark?.path.copy(using: &place)
            layer.strokeColor = mark?.stroke
            layer.fillColor = mark?.fill
            layer.lineWidth = (mark?.width ?? 0) * page.placeScale
            layer.lineDashPattern = mark?.dashes.map { $0 * page.placeScale as NSNumber }
        }
    }

    func hide() {
        for layer in layers {
            layer.path = nil
        }
    }

    private func addLayer() -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.actions = ["path", "strokeColor", "fillColor", "lineWidth"].reduce(into: [:]) { $0[$1] = NSNull() }
        layer.zPosition = 9
        layer.lineCap = .round
        layer.lineJoin = .round
        parent.addSublayer(layer)
        return layer
    }
}

/// A line or an area of an item.
private struct Mark {
    let path: CGPath
    let stroke: CGColor?
    var fill: CGColor?
    var width: CGFloat = 0
    var dashes: [CGFloat] = []

    static func marks(of item: PageItem, isDark: Bool) -> [Mark] {
        switch item {
        case .shape(let shape):
            return [
                Mark(
                    path: shape.path,
                    stroke: shape.stroke?.color(isDark: isDark),
                    fill: shape.fillColor(isDark: isDark),
                    width: shape.stroke?.width ?? 0,
                    dashes: shape.dashes
                )
            ]
        case .connector(let connector):
            let outline = ConnectorOutline(connector)
            let color = connector.stroke.color(isDark: isDark)
            let width = connector.stroke.width
            return [Mark(path: .make(outline.line), stroke: color, width: width, dashes: connector.dashes)]
                + outline.heads.map { head in
                    Mark(path: .make(head.path), stroke: color, fill: head.isFilled ? color : nil, width: width)
                }
        case .ink, .group, .other: return []
        }
    }
}
