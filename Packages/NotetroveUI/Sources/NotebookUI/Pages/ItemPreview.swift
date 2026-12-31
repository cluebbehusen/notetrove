import NotebookFormat
import NotebookGeometry
import NotebookRender
import UIKit

/// Shapes and connectors above the pages while they change. Drawing the page for every movement would take too long.
final class ItemPreview {
    private let parent: CALayer
    private var layers: [CAShapeLayer] = []
    private var labels: [CALayer] = []

    init(in parent: CALayer) {
        self.parent = parent
    }

    /// Writing can be seen through a sheer fill. It would come back only when the pen is lifted otherwise.
    func show(_ items: [PageItem], on page: PageView, isSheer: Bool = false) {
        let marks = items.flatMap { Mark.marks(of: $0, isDark: page.isDark, isSheer: isSheer) }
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
        showLabels(of: items, on: page)
    }

    private func showLabels(of items: [PageItem], on page: PageView) {
        let pictures = items.flatMap(\.nested).compactMap {
            $0.labelPicture(scale: page.pixelScale, isDark: page.isDark)
        }
        while labels.count < pictures.count {
            let layer = CALayer()
            layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
            layer.zPosition = 9.1
            parent.addSublayer(layer)
            labels.append(layer)
        }
        for (index, layer) in labels.enumerated() {
            layer.contents = pictures.indices.contains(index) ? pictures[index].image : nil
            if pictures.indices.contains(index) { layer.frame = pictures[index].place.applying(page.placeInContent) }
        }
    }

    func hide() {
        for layer in layers {
            layer.path = nil
        }
        for label in labels {
            label.contents = nil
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

    static func marks(of item: PageItem, isDark: Bool, isSheer: Bool) -> [Mark] {
        switch item {
        case .shape(let shape):
            let fill = shape.fillColor(isDark: isDark)
            return [
                Mark(
                    path: shape.path,
                    stroke: shape.stroke?.color(isDark: isDark),
                    fill: isSheer ? fill.flatMap { $0.copy(alpha: $0.alpha / 2) } : fill,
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
        case .group(let group): return group.items.flatMap { marks(of: $0, isDark: isDark, isSheer: isSheer) }
        case .ink(let layer):
            // Only in a group that a line leads to. Its real look comes back when the pen is lifted.
            return layer.strokes.map { stroke in
                let points = stroke.points.map { stroke.transform.applied(to: PagePoint(x: $0.x, y: $0.y)) }
                let path = CGMutablePath()
                path.addLines(between: points.map { CGPoint($0) })
                let style = LineStyle(color: stroke.color, width: stroke.points.map(\.width).max() ?? 0)
                return Mark(path: path, stroke: style.color(isDark: isDark), width: style.width)
            }
        case .other: return []
        }
    }
}
