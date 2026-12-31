public import NotebookFormat

extension PathData {
    /// How far the controls of a curve are from its ends so that it looks like a quarter of a circle.
    private static let roundness = 0.552_284_75

    static func polygon(_ points: [PagePoint], isClosed: Bool = true) -> PathData {
        let lines = points.dropFirst().map(Element.line)
        return PathData(points.prefix(1).map(Element.move) + lines + (isClosed ? [.close] : []))
    }

    static func ellipse(in frame: PageRect) -> PathData {
        roundedRectangle(in: frame, corners: PagePoint(x: frame.width / 2, y: frame.height / 2))
    }

    /// `corners` is the size of a rounded corner along both sides.
    static func roundedRectangle(in frame: PageRect, corners: PagePoint) -> PathData {
        let (left, top) = (frame.x, frame.y)
        let (right, bottom) = (frame.x + frame.width, frame.y + frame.height)
        let (across, down) = (corners.x, corners.y)
        let (nearX, nearY) = (across * (1 - roundness), down * (1 - roundness))
        func point(_ x: Double, _ y: Double) -> PagePoint {
            PagePoint(x: x, y: y)
        }
        return PathData([
            .move(point(left + across, top)),
            .line(point(right - across, top)),
            .cubic(point(right - nearX, top), point(right, top + nearY), point(right, top + down)),
            .line(point(right, bottom - down)),
            .cubic(point(right, bottom - nearY), point(right - nearX, bottom), point(right - across, bottom)),
            .line(point(left + across, bottom)),
            .cubic(point(left + nearX, bottom), point(left, bottom - nearY), point(left, bottom - down)),
            .line(point(left, top + down)),
            .cubic(point(left, top + nearY), point(left + nearX, top), point(left + across, top)),
            .close,
        ])
    }
}

extension PageRect {
    /// Clockwise from the top left.
    public var corners: [PagePoint] {
        [PagePoint(x: 0, y: 0), PagePoint(x: 1, y: 0), PagePoint(x: 1, y: 1), PagePoint(x: 0, y: 1)].map(point)
    }

    /// The place of a position from 0 to 1 relative to the rectangle.
    public func point(at position: PagePoint) -> PagePoint {
        PagePoint(x: x + position.x * width, y: y + position.y * height)
    }
}

extension PageShape {
    private static let triangle = [PagePoint(x: 0.5, y: 0), PagePoint(x: 1, y: 1), PagePoint(x: 0, y: 1)]
    private static let diamond = [
        PagePoint(x: 0.5, y: 0), PagePoint(x: 1, y: 0.5), PagePoint(x: 0.5, y: 1), PagePoint(x: 0, y: 0.5),
    ]

    /// The outline before the shape is turned.
    public var outline: PathData {
        switch kind {
        case .rectangle(let radius):
            let corner = min(radius, frame.width / 2, frame.height / 2)
            return corner > 0
                ? .roundedRectangle(in: frame, corners: PagePoint(x: corner, y: corner)) : .polygon(frame.corners)
        case .ellipse: return .ellipse(in: frame)
        case .triangle: return .polygon(Self.triangle.map(frame.point))
        case .diamond: return .polygon(Self.diamond.map(frame.point))
        case .polygon(let points): return .polygon(points.map(frame.point))
        case .polyline(let points): return .polygon(points.map(frame.point), isClosed: false)
        }
    }

    /// Turns the outline and the label to where they are.
    public var turn: PageTransform {
        rotation == 0 ? .identity : .turning(by: rotation * .pi / 180, around: frame.center)
    }

    /// The box around the turned frame.
    public var bounds: PageRect {
        box(around: frame)
    }

    /// The box around everything that is drawn.
    public var drawnBounds: PageRect {
        let margin = (stroke?.width ?? 0) / 2
        let outline = PageRect(
            x: frame.x - margin,
            y: frame.y - margin,
            width: frame.width + 2 * margin,
            height: frame.height + 2 * margin
        )
        return box(around: label?.bounds.map(outline.union) ?? outline)
    }

    private func box(around rect: PageRect) -> PageRect {
        let corners = rect.corners.map(turn.applied)
        return PageRect(around: corners[0], corners)
    }
}
