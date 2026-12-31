public import NotebookFormat

/// The lines of an item where they are on the page. Used to find what a point touches or a lasso encloses.
public struct ItemTrace: Sendable {
    private struct Part {
        let sides: [Segment]
        /// `nil` for an open line, which contains nothing.
        let area: Region?
        let halfWidth: Double

        func encloses(_ lines: [StrokeTrace.Line]) -> Bool {
            guard let area else { return false }
            return lines.allSatisfy { line in
                let segment = Segment(start: line.start, end: line.end)
                let margins = [(line.radius, 0), (-line.radius, 0), (0, line.radius), (0, -line.radius)]
                return [line.start, line.end].allSatisfy { end in
                    margins.allSatisfy { area.contains(end + PagePoint(x: $0.0, y: $0.1)) }
                }
                    // A line can leave a concave shape and come back.
                    && !sides.contains { $0.crosses(segment) }
            }
        }
    }

    private let parts: [Part]
    private let strokes: [StrokeTrace]

    public init(_ shape: PageShape) {
        let outline = shape.outline.map(shape.turn.applied)
        parts = [
            Part(
                sides: outline.sides,
                area: outline.isClosed ? Region(outline) : nil,
                halfWidth: (shape.stroke?.width ?? 0) / 2
            )
        ]
        strokes = []
    }

    public init(_ connector: PageConnector) {
        parts = [Part(sides: connector.path.sides, area: nil, halfWidth: connector.stroke.width / 2)]
        strokes = []
    }

    /// A group is all of its members together.
    public init(_ item: PageItem) {
        switch item {
        case .shape(let shape): self.init(shape)
        case .connector(let connector): self.init(connector)
        case .ink(let layer): self.init(parts: [], strokes: layer.strokes.map(StrokeTrace.init))
        case .group(let group):
            let traces = group.items.map(ItemTrace.init)
            self.init(parts: traces.flatMap(\.parts), strokes: traces.flatMap(\.strokes))
        case .other: self.init(parts: [], strokes: [])
        }
    }

    private init(parts: [Part], strokes: [StrokeTrace]) {
        self.parts = parts
        self.strokes = strokes
    }

    /// Whether a round tool with this radius touches a line on its way from one point to another.
    public func isTouched(from start: PagePoint, to end: PagePoint, radius: Double) -> Bool {
        let tool = Segment(start: start, end: end)
        return parts.contains { part in
            part.sides.contains { $0.distance(to: tool) <= radius + part.halfWidth }
        } || strokes.contains { $0.isTouched(from: start, to: end, radius: radius) }
    }

    /// Whether a point is inside of a shape.
    public func contains(_ point: PagePoint) -> Bool {
        parts.contains { $0.area?.contains(point) == true }
    }

    /// Whether everything that is visible of a stroke is inside of one shape, with its whole width.
    public func contains(_ trace: StrokeTrace) -> Bool {
        let lines = trace.lines
        return !lines.isEmpty && parts.contains { $0.encloses(lines) }
    }

    /// Whether everything is inside of one shape.
    public func contains(_ other: ItemTrace) -> Bool {
        let lines = other.parts.flatMap { part in
            part.sides.map { StrokeTrace.Line(start: $0.start, end: $0.end, radius: part.halfWidth) }
        }
        return parts.contains { $0.encloses(lines + other.strokes.flatMap(\.lines)) }
    }

    /// A long side can be partly in a region.
    private static let partsPerSide = 16

    /// Whether more than half of all lines is in a region.
    public func isMostly(in region: Region) -> Bool {
        let lines = strokes.flatMap(\.lines).map { Segment(start: $0.start, end: $0.end) }
        let (inside, total) = (parts.flatMap(\.sides) + lines).reduce((0.0, 0.0)) { sum, side in
            let length = side.start.distance(to: side.end)
            let count = (0..<Self.partsPerSide).count { part in
                let position = (Double(part) + 0.5) / Double(Self.partsPerSide)
                return region.contains(side.start + (side.end - side.start) * position)
            }
            return (sum.0 + length * Double(count) / Double(Self.partsPerSide), sum.1 + length)
        }
        return inside > total / 2
    }
}

extension PathData {
    fileprivate var isClosed: Bool { elements.last == .close }

    /// The first part of the path as straight lines.
    var sides: [Segment] {
        let points = flattened[0]
        return zip(points, points.dropFirst() + (isClosed ? points.prefix(1) : [])).map(Segment.init)
    }
}

extension PageItem {
    /// The box around everything that is drawn. `nil` for items that this version doesn't know, and for groups without
    /// anything that can be seen.
    public var bounds: PageRect? {
        switch self {
        case .shape(let shape): shape.drawnBounds
        case .connector(let connector): connector.bounds
        case .ink(let layer): layer.strokes.compactMap { StrokeTrace($0).bounds }.union
        case .group(let group): group.items.compactMap(\.bounds).union
        case .other: nil
        }
    }

    /// The box around the outlines of shapes. How thick their lines are doesn't matter when they line up. `nil` if there are
    /// none.
    public var outlineBounds: PageRect? {
        nested.compactMap(\.shape).map(\.bounds).union
    }
}

extension [PageRect] {
    /// `nil` if there are none.
    public var union: PageRect? {
        dropFirst().reduce(first) { $0?.union($1) }
    }
}

extension PageContents {
    /// The box around everything on a page, `nil` if it is empty. Tracing every stroke would take too long for a full
    /// canvas, so the box can be a little too large.
    public var extent: PageRect? {
        items.compactMap(\.extent).union
    }
}

extension PageItem {
    fileprivate var extent: PageRect? {
        switch self {
        case .ink(let layer): layer.strokes.compactMap(\.extent).union
        case .group(let group): group.items.compactMap(\.extent).union
        case .shape, .connector: bounds
        case .other(_, let frame): frame
        }
    }
}

extension Stroke {
    fileprivate var extent: PageRect? {
        let reach = points.reduce(0) { max($0, $1.width, $1.height) } / 2
        let box = PageRect(around: points.map { PagePoint(x: $0.x, y: $0.y) }, margin: reach)
        return box.flatMap { PageRect(around: $0.corners.map(transform.applied)) }
    }
}
