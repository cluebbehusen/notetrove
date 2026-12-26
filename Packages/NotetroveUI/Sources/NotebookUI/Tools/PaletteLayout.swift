import CoreGraphics

/// Where the buttons of the Pencil palette are, for a tip at a certain place.
nonisolated struct PaletteLayout: Equatable {
    enum Shape: String, CaseIterable {
        case arc, box
    }

    /// The smallest target that a fingertip hits well.
    static let itemSize: CGFloat = 44
    /// The glass reaches this far beyond the buttons.
    static let padding: CGFloat = 5
    private static let distance: CGFloat = itemSize + 3
    /// Closer to the tip, the Pencil itself would cover the buttons.
    private static let smallestRadius: CGFloat = 78
    private static let boxDistance: CGFloat = 30
    private static let boxColumns = 4

    let shape: Shape
    /// The middle of each button.
    let items: [CGPoint]
    /// The middle of the circle on which the buttons of the arc lie.
    let center: CGPoint
    let radius: CGFloat
    /// The angles of the first and the last button of the arc.
    let angles: ClosedRange<CGFloat>
    /// Everything that the palette covers.
    let frame: CGRect

    /// `handAngle` is the direction in which the hand is, seen from the tip, in radians and clockwise from the right.
    init(_ shape: Shape, count: Int, tip: CGPoint, handAngle: CGFloat, in bounds: CGRect) {
        switch shape {
        case .arc: self.init(arcOf: count, tip: tip, away: handAngle + .pi, in: bounds)
        case .box: self.init(boxOf: count, tip: tip, away: handAngle + .pi, in: bounds)
        }
    }

    // MARK: Arc

    /// A row of buttons with the same distance from the tip.
    private struct Arc {
        let radius: CGFloat
        let angles: ClosedRange<CGFloat>
        let items: [CGPoint]

        init(count: Int, tip: CGPoint, radius: CGFloat, direction: CGFloat) {
            let step = 2 * asin(PaletteLayout.distance / 2 / radius)
            let half = step * CGFloat(count - 1) / 2
            self.radius = radius
            angles = (direction - half)...(direction + half)
            items = (0..<count).map { index in
                let angle = direction - half + step * CGFloat(index)
                return CGPoint(x: tip.x + radius * cos(angle), y: tip.y + radius * sin(angle))
            }
        }
    }

    /// The buttons span at most half a circle. With more of them, the circle gets larger.
    ///
    /// To stay on the screen, the arc turns, and in a corner it also gets flatter.
    private init(arcOf count: Int, tip: CGPoint, away: CGFloat, in bounds: CGRect) {
        let margin = Self.itemSize / 2 + Self.padding
        let room = bounds.insetBy(dx: margin, dy: margin)
        let smallest = max(Self.smallestRadius, Self.distance / 2 / sin(.pi / 2 / CGFloat(max(count - 1, 1))))
        let turns = (0...12).flatMap { [CGFloat($0), -CGFloat($0)] }.map { $0 * .pi / 12 }
        let arcs = (0...8).lazy.flatMap { growth in
            turns.lazy.map { turn in
                Arc(count: count, tip: tip, radius: smallest * pow(1.25, CGFloat(growth)), direction: away + turn)
            }
        }
        let arc =
            arcs.first { $0.items.allSatisfy(room.contains) }
            ?? Arc(count: count, tip: tip, radius: smallest, direction: away)
        items = arc.items
        center = tip
        radius = arc.radius
        angles = arc.angles
        frame = Self.extent(of: arc.items).insetBy(dx: -margin, dy: -margin)
        shape = .arc
    }

    // MARK: Box

    private init(boxOf count: Int, tip: CGPoint, away: CGFloat, in bounds: CGRect) {
        let columns = min(count, Self.boxColumns)
        let rows = (count + columns - 1) / columns
        let size = CGSize(
            width: CGFloat(columns) * Self.itemSize + 2 * Self.padding,
            height: CGFloat(rows) * Self.itemSize + 2 * Self.padding
        )
        // The nearest edge of the box has this distance from the tip, whatever the direction.
        let direction = CGPoint(x: cos(away), y: sin(away))
        let reach = min(
            size.width / 2 / max(abs(direction.x), 0.001),
            size.height / 2 / max(abs(direction.y), 0.001)
        )
        let middle = CGPoint(
            x: tip.x + direction.x * (reach + Self.boxDistance),
            y: tip.y + direction.y * (reach + Self.boxDistance)
        )
        var frame = CGRect(
            x: middle.x - size.width / 2,
            y: middle.y - size.height / 2,
            width: size.width,
            height: size.height
        )
        frame = Self.moved(frame, into: bounds, avoiding: tip)
        let first = CGPoint(
            x: frame.minX + Self.padding + Self.itemSize / 2,
            y: frame.minY + Self.padding + Self.itemSize / 2
        )
        items = (0..<count).map { index in
            CGPoint(
                x: first.x + CGFloat(index % columns) * Self.itemSize,
                y: first.y + CGFloat(index / columns) * Self.itemSize
            )
        }
        self.frame = frame
        center = tip
        radius = 0
        angles = 0...0
        shape = .box
    }

    /// Moves a box onto the screen. If it would cover the tip there, it goes to the other side of it.
    private static func moved(_ frame: CGRect, into bounds: CGRect, avoiding tip: CGPoint) -> CGRect {
        let shift = shift(of: frame, into: bounds)
        let moved = frame.offsetBy(dx: shift.x, dy: shift.y)
        guard moved.insetBy(dx: -boxDistance / 2, dy: -boxDistance / 2).contains(tip) else { return moved }
        let above = tip.y - boxDistance - frame.height
        let y = above >= bounds.minY ? above : tip.y + boxDistance
        return CGRect(origin: CGPoint(x: moved.minX, y: y), size: frame.size)
    }

    private static func extent(of points: [CGPoint]) -> CGRect {
        points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// How far something has to move to be inside of the bounds.
    private static func shift(of frame: CGRect, into bounds: CGRect) -> CGPoint {
        CGPoint(
            x: max(bounds.minX - frame.minX, 0) + min(bounds.maxX - frame.maxX, 0),
            y: max(bounds.minY - frame.minY, 0) + min(bounds.maxY - frame.maxY, 0)
        )
    }
}
