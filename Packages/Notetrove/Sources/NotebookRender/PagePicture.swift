public import CoreGraphics
public import NotebookFormat
import NotebookGeometry

/// A page with its paper, finished ink, and objects.
public struct PagePicture: Sendable {
    private static let mostMarks = 100_000.0

    /// The highlighter glows on dark paper. At full strength, writing on it would be hard to read.
    public static let darkHighlightOpacity = 0.3
    private let size: CGSize
    /// A canvas has no edges, and nothing on it but its color.
    private let isCanvas: Bool
    private let ink: InkPicture
    private let background: Background
    /// What is on the paper, from bottom to top.
    private let parts: [Part]
    /// Around everything but the ink that isn't in a group.
    private let boxes: [ItemID: CGRect]

    private enum Part {
        /// The number of an ink layer.
        case ink(Int)
        /// With the box around it, so that a small part of a full page is drawn quickly.
        case shape(PageShape, CGRect)
        case connector(PageConnector, CGRect)
        /// The place of something that this version of the app can't draw.
        case frame(CGRect)
    }

    /// `old` is an earlier picture of the same page. What hasn't changed is taken from there.
    public init(_ contents: PageContents, reusing old: PagePicture? = nil) {
        size = CGSize(width: contents.width, height: contents.height)
        isCanvas = contents.isCanvas
        background = contents.background
        var layers = 0
        let frame = contents.isCanvas ? nil : Self.frame(of: contents.background, on: size).map(Part.frame)
        parts = [frame].compactMap(\.self) + Self.parts(of: contents.items, layers: &layers)
        ink = InkPicture(contents, reusing: old?.ink)
        boxes = contents.items.reduce(into: [:]) { boxes, item in
            if case .ink = item { return }
            boxes[item.id] = item.bounds.map { CGRect($0) }
        }
    }

    /// The place of a PDF or an image behind the page, which this version of the app can't draw either.
    private static func frame(of background: Background, on size: CGSize) -> CGRect? {
        guard let asset = background.asset else { return nil }
        // At the edge of the page, the line would be hard to see.
        return (asset.rect.map(CGRect.init) ?? CGRect(origin: .zero, size: size)).insetBy(dx: 6, dy: 6)
    }

    private static func parts(of items: [PageItem], layers: inout Int) -> [Part] {
        items.flatMap { item -> [Part] in
            switch item {
            case .ink:
                layers += 1
                return [.ink(layers - 1)]
            case .shape(let shape): return [.shape(shape, CGRect(shape.drawnBounds))]
            case .connector(let connector): return [.connector(connector, CGRect(connector.bounds))]
            case .group(let group): return parts(of: group.items, layers: &layers)
            case .other(_, let frame): return frame.map { [.frame(CGRect($0))] } ?? []
            }
        }
    }

    /// Where some strokes, shapes, connectors, and groups can be seen, or `nil` if none of them is here.
    public func bounds(of selection: PageSelection) -> CGRect? {
        let all = selection.items.compactMap { boxes[$0] } + [ink.bounds(of: selection.strokes)].compactMap(\.self)
        return all.dropFirst().reduce(all.first) { $0?.union($1) }
    }

    /// Whether nothing but paper can be seen in `rect`.
    public func isEmpty(in rect: CGRect) -> Bool {
        ink.isEmpty(in: rect)
            && parts.allSatisfy { part in
                switch part {
                case .ink: true
                case .shape(_, let box), .connector(_, let box), .frame(let box):
                    !box.insetBy(dx: -1, dy: -1).intersects(rect)
                }
            }
    }

    /// The part of the page in `rect`. `scale` is the number of pixels for a point of the page.
    @InkRendering public func image(of rect: CGRect, scale: CGFloat, isDark: Bool = false) -> CGImage? {
        Self.image(of: rect, scale: scale) { context in
            draw(rect, scale: scale, isDark: isDark, in: context)
        }
    }

    /// The same without paper. For what is being moved over a page.
    @InkRendering public func objectsImage(of rect: CGRect, scale: CGFloat, isDark: Bool = false) -> CGImage? {
        Self.image(of: rect, scale: scale) { context in
            drawParts(rect, scale: scale, isDark: isDark, in: context)
        }
    }

    /// Makes a bitmap for a part of a page, and lets `draw` fill it in the coordinates of the page.
    @InkRendering static func image(of rect: CGRect, scale: CGFloat, draw: (CGContext) -> Void) -> CGImage? {
        guard let context = context(for: rect, scale: scale) else { return nil }
        draw(context)
        return context.makeImage()
    }

    /// An empty bitmap for a part of a page, in the coordinates of the page.
    static func context(for rect: CGRect, scale: CGFloat) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: Int((rect.width * scale).rounded(.up)),
                height: Int((rect.height * scale).rounded(.up)),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -rect.minX, y: -rect.minY)
        return context
    }

    /// Draws into a context whose origin is the top left corner of the page.
    @InkRendering func draw(_ rect: CGRect, scale: CGFloat, isDark: Bool, in context: CGContext) {
        let visible = isCanvas ? rect : rect.intersection(CGRect(origin: .zero, size: size))
        guard !visible.isEmpty else { return }
        context.saveGState()
        context.clip(to: visible)
        drawPaper(rect, isDark: isDark, in: context)
        drawParts(rect, scale: scale, isDark: isDark, in: context)
        context.restoreGState()
    }

    @InkRendering private func drawParts(_ rect: CGRect, scale: CGFloat, isDark: Bool, in context: CGContext) {
        for part in parts {
            switch part {
            case .ink(let layer): ink.drawLayer(layer, rect, scale: scale, isDark: isDark, in: context)
            case .shape(let shape, let box) where box.insetBy(dx: -1, dy: -1).intersects(rect):
                shape.draw(isDark: isDark, in: context)
            case .connector(let connector, let box) where box.insetBy(dx: -1, dy: -1).intersects(rect):
                connector.draw(isDark: isDark, in: context)
            case .shape, .connector: break
            case .frame(let frame): drawFrame(frame, isDark: isDark, in: context)
            }
        }
    }

    // MARK: Paper

    private func drawPaper(_ rect: CGRect, isDark: Bool, in context: CGContext) {
        let color = isDark ? background.color.asDarkPaper : background.color
        context.setFillColor(color.cgColor)
        context.fill(rect)
        guard !isCanvas else { return }
        drawPattern(rect, isDark: isDark, in: context)
        if let margin = background.pattern.margin {
            let color = background.pattern.marginColor
            context.setFillColor((isDark ? color.asDarkPaper : color).cgColor)
            context.fill(CGRect(x: margin - 0.35, y: 0, width: 0.7, height: size.height))
        }
    }

    /// Whether the pattern of the whole page is reasonable to draw. All parts of a page have to agree about this.
    private var hasDrawablePattern: Bool {
        let rows = size.height / background.pattern.spacing
        let columns = size.width / background.pattern.spacing
        return switch background.pattern.kind {
        case .blank: false
        case .ruled: rows <= Self.mostMarks
        case .grid: rows + columns <= Self.mostMarks
        case .dots: rows * columns <= Self.mostMarks
        }
    }

    private func drawPattern(_ rect: CGRect, isDark: Bool, in context: CGContext) {
        guard hasDrawablePattern else { return }
        let pattern = background.pattern
        context.setFillColor((isDark ? pattern.color.asDarkPaper : pattern.color).cgColor)
        switch pattern.kind {
        case .blank: break
        case .ruled: fillRows(rect, in: context)
        case .grid:
            fillRows(rect, in: context)
            for x in positions(from: pattern.origin.x, in: rect.minX...rect.maxX) {
                context.fill(CGRect(x: x - pattern.width / 2, y: 0, width: pattern.width, height: size.height))
            }
        case .dots:
            for y in positions(from: pattern.origin.y, in: rect.minY...rect.maxY) {
                for x in positions(from: pattern.origin.x, in: rect.minX...rect.maxX) {
                    let radius = pattern.width / 2
                    context.fillEllipse(
                        in: CGRect(x: x - radius, y: y - radius, width: pattern.width, height: pattern.width)
                    )
                }
            }
        }
    }

    private func fillRows(_ rect: CGRect, in context: CGContext) {
        let pattern = background.pattern
        for y in positions(from: pattern.origin.y, in: rect.minY...rect.maxY) {
            context.fill(CGRect(x: 0, y: y - pattern.width / 2, width: size.width, height: pattern.width))
        }
    }

    /// The lines of the pattern that can be seen in a range. There are none before the origin.
    private func positions(from origin: Double, in range: ClosedRange<CGFloat>) -> [CGFloat] {
        let pattern = background.pattern
        let first = max(((range.lowerBound - pattern.width - origin) / pattern.spacing).rounded(.up), 0)
        let last = ((range.upperBound + pattern.width - origin) / pattern.spacing).rounded(.down)
        guard first <= last else { return [] }
        return (Int(first)...Int(last)).map { origin + Double($0) * pattern.spacing }
    }

    private func drawFrame(_ frame: CGRect, isDark: Bool, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(CGColor(gray: isDark ? 0.6 : 0.5, alpha: 1))
        context.setLineWidth(1)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.stroke(frame)
        context.restoreGState()
    }
}

extension PageColor {
    private static let darkPaper = PageColor(rgba: 0x1D1D_1DFF)

    /// Paper turns dark, and lines and areas on it get as much lighter than the paper as they were darker before.
    var asDarkPaper: PageColor {
        let parts = [24, 16, 8].map { Double(rgba >> $0 & 0xFF) / 255 }
        let paper = [24, 16, 8].map { Double(Self.darkPaper.rgba >> $0 & 0xFF) / 255 }
        let lightness = parts.reduce(0, +) / 3
        let mixed = zip(parts, paper).map { part, paper in
            paper + (1 - lightness) * 0.8 + (part - lightness) * 0.4
        }
        return PageColor(
            rgba: mixed.reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) } << 8 | rgba & 0xFF
        )
    }
}
