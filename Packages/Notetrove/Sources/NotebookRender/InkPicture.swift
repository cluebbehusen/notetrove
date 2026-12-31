public import CoreGraphics
public import NotebookFormat
import PencilKit

/// The finished ink of a page, ready to be drawn.
///
/// Converting a thousand strokes takes a while, so a new picture takes over the unchanged ones from the last.
struct InkPicture: Sendable {
    private struct Mark {
        let source: Stroke
        let stroke: PKStroke
        let bounds: CGRect
    }

    private struct Layer {
        let isMultiplied: Bool
        let marks: [Mark]
    }

    private let layers: [Layer]

    init(_ contents: PageContents, reusing old: InkPicture? = nil) {
        let known = Dictionary(
            (old?.layers.flatMap(\.marks) ?? []).map { ($0.source.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        layers = Self.inkLayers(in: contents.items).map { layer in
            let marks = layer.strokes.map { source in
                if let mark = known[source.id], mark.source == source { return mark }
                let stroke = PKStroke(source)
                return Mark(source: source, stroke: stroke, bounds: stroke.renderBounds)
            }
            return Layer(isMultiplied: layer.isMultiplied, marks: marks)
        }
    }

    private static func inkLayers(in items: [PageItem]) -> [InkLayer] {
        items.flatMap { item -> [InkLayer] in
            switch item {
            case .ink(let layer): [layer]
            case .group(let group): inkLayers(in: group.items)
            case .shape, .connector, .other: []
            }
        }
    }

    /// Where these strokes can be seen, or `nil` if none of them is here.
    func bounds(of strokes: Set<StrokeID>) -> CGRect? {
        let bounds = layers.flatMap(\.marks).filter { strokes.contains($0.source.id) }.map(\.bounds)
        return bounds.dropFirst().reduce(bounds.first) { $0?.union($1) }
    }

    func isEmpty(in rect: CGRect) -> Bool {
        layers.allSatisfy { layer in layer.marks.allSatisfy { !$0.bounds.intersects(rect) } }
    }

    /// The layers are counted from bottom to top, including those in groups.
    @InkRendering func drawLayer(_ index: Int, _ rect: CGRect, scale: CGFloat, isDark: Bool, in context: CGContext) {
        let layer = layers[index]
        let strokes = layer.marks.filter { $0.bounds.intersects(rect) }.map(\.stroke)
        guard !strokes.isEmpty,
            let image = PKDrawing(strokes: strokes).cgImage(from: rect, scale: scale, isDark: isDark)
        else { return }
        context.saveGState()
        if layer.isMultiplied {
            context.setBlendMode(isDark ? .normal : .multiply)
            context.setAlpha(isDark ? PagePicture.darkHighlightOpacity : 1)
        }
        context.translateBy(x: 0, y: rect.minY + rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: rect)
        context.restoreGState()
    }
}

extension PKDrawing {
    /// PencilKit takes the appearance from the surroundings and changes dark ink to light itself.
    @InkRendering func cgImage(from rect: CGRect, scale: CGFloat, isDark: Bool) -> CGImage? {
        var result: CGImage?
        #if canImport(UIKit)
            UITraitCollection(userInterfaceStyle: isDark ? .dark : .light).performAsCurrent {
                result = image(from: rect, scale: scale).cgImage
            }
        #else
            NSAppearance(named: isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                result = image(from: rect, scale: scale).cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
        #endif
        return result
    }
}
