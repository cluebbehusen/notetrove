public import CoreGraphics
public import NotebookFormat
import NotebookGeometry

extension PageShape {
    /// The outline where it is on the page. For showing a shape while its size changes.
    public var path: CGPath {
        .make(outline.map(turn.applied))
    }

    /// The lengths of dashes and gaps, or nothing for a solid line.
    public var dashes: [CGFloat] {
        stroke?.dashes(along: outline) ?? []
    }

    /// `nil` if nothing is filled.
    public func fillColor(isDark: Bool) -> CGColor? {
        canBeFilled ? fill?.fillColor(isDark: isDark) : nil
    }

    func draw(isDark: Bool, in context: CGContext) {
        context.saveGState()
        context.concatenate(CGAffineTransform(turn))
        let path = CGPath.make(outline)
        if let color = fillColor(isDark: isDark) {
            context.setFillColor(color)
            context.addPath(path)
            context.fillPath()
        }
        if let stroke {
            context.stroke(outline, stroke, isDark: isDark)
        }
        label?.draw(isDark: isDark, in: context)
        context.restoreGState()
    }

    private var canBeFilled: Bool {
        if case .polyline = kind { false } else { true }
    }
}

extension PageConnector {
    /// The lengths of dashes and gaps, or nothing for a solid line.
    public var dashes: [CGFloat] {
        stroke.dashes(along: ConnectorOutline(self).line)
    }

    func draw(isDark: Bool, in context: CGContext) {
        let outline = ConnectorOutline(self)
        context.saveGState()
        context.stroke(outline.line, stroke, isDark: isDark)
        // A dashed head would hardly look like one.
        context.setLineDash(phase: 0, lengths: [])
        for head in outline.heads {
            context.addPath(.make(head.path))
            context.drawPath(using: head.isFilled ? .fillStroke : .stroke)
        }
        context.restoreGState()
        label?.draw(isDark: isDark, in: context)
    }
}

extension CGContext {
    /// Also sets the color of filled heads.
    fileprivate func stroke(_ path: PathData, _ style: LineStyle, isDark: Bool) {
        let color = style.color(isDark: isDark)
        setStrokeColor(color)
        setFillColor(color)
        setLineWidth(style.width)
        setLineCap(.round)
        setLineJoin(.round)
        setLineDash(phase: 0, lengths: style.dashes(along: path))
        guard style.width > 0 else { return }
        addPath(.make(path))
        strokePath()
    }
}

extension PageColor {
    /// The color of an area that is filled with it.
    public func fillColor(isDark: Bool) -> CGColor {
        (isDark ? asDarkPaper : self).cgColor
    }
}

extension LineStyle {
    public func color(isDark: Bool) -> CGColor {
        (isDark ? color.asDarkInk : color).cgColor
    }

    /// Of a dash and of the gap after it, or nothing for a solid line.
    public var dashLengths: [CGFloat] {
        dash.lengths.map { $0 * width }
    }

    /// A line with more dashes takes too long to draw, and nobody could tell them apart.
    private static let mostDashes = 20_000.0

    /// The length of a dash and of the gap after it, or nothing for a solid line.
    fileprivate func dashes(along path: PathData) -> [CGFloat] {
        let points = path.points
        let length = zip(points, points.dropFirst()).map { $0.distance(to: $1) }.reduce(0, +)
        let dashes = dashLengths
        return length < dashes.reduce(0, +) * Self.mostDashes ? dashes : []
    }
}

extension LineStyle.Dash {
    /// Of a dash and of the gap after it, in widths of the line.
    fileprivate var lengths: [Double] {
        switch self {
        case .solid: []
        case .dashed: [4, 3]
        case .dotted: [0.01, 2.2]
        }
    }
}
