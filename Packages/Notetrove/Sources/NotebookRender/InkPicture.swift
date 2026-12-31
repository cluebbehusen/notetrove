public import CoreGraphics
public import NotebookFormat
import PencilKit

/// The finished ink of a page, ready to be drawn.
///
/// Converting a thousand strokes takes a while, so a new picture takes over the unchanged ones from the last.
public struct InkPicture: Sendable {
    private struct Mark {
        let source: Stroke
        let stroke: PKStroke
        let bounds: CGRect
    }

    private struct Layer {
        let isMultiplied: Bool
        let marks: [Mark]
    }

    /// The highlighter glows on dark paper. At full strength, writing on it would be hard to read.
    public static let darkHighlightOpacity = 0.3

    private let layers: [Layer]

    public init(_ contents: PageContents, reusing old: InkPicture? = nil, hiding hidden: Set<StrokeID> = []) {
        let known = Dictionary(
            (old?.layers.flatMap(\.marks) ?? []).map { ($0.source.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        layers = Self.inkLayers(in: contents.items).map { layer in
            let marks = layer.strokes.filter { !hidden.contains($0.id) }.map { source in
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
    public func bounds(of strokes: Set<StrokeID>) -> CGRect? {
        let bounds = layers.flatMap(\.marks).filter { strokes.contains($0.source.id) }.map(\.bounds)
        return bounds.dropFirst().reduce(bounds.first) { $0?.union($1) }
    }

    /// Only the ink, without paper. For strokes that are being moved over a page.
    @InkRendering public func image(of rect: CGRect, scale: CGFloat, isDark: Bool = false) -> CGImage? {
        PagePicture.image(of: rect, scale: scale) { context in
            draw(rect, scale: scale, isDark: isDark, in: context)
        }
    }

    /// Draws the part of the ink in `rect` into a context with page coordinates.
    @InkRendering func draw(_ rect: CGRect, scale: CGFloat, isDark: Bool, in context: CGContext) {
        for index in layers.indices {
            drawLayer(index, rect, scale: scale, isDark: isDark, in: context)
        }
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
            context.setAlpha(isDark ? Self.darkHighlightOpacity : 1)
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
