public import NotebookFormat

extension PageShape {
    private static let textMargin = PagePoint(x: 6, y: 4)

    /// The largest area for text that is inside of the outline, before the shape is turned.
    public var textArea: PageRect {
        let part = textPart
        let (width, height) = (frame.width * part.width, frame.height * part.height)
        let margin = PagePoint(x: min(Self.textMargin.x, width / 4), y: min(Self.textMargin.y, height / 4))
        return PageRect(
            x: frame.x + frame.width * part.x + margin.x,
            y: frame.y + frame.height * part.y + margin.y,
            width: width - 2 * margin.x,
            height: height - 2 * margin.y
        )
    }

    /// Relative to the frame.
    private var textPart: PageRect {
        switch kind {
        case .rectangle, .polyline: PageRect(x: 0, y: 0, width: 1, height: 1)
        case .ellipse, .polygon: PageRect(x: 0.146, y: 0.146, width: 0.708, height: 0.708)
        case .diamond: PageRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        case .triangle: PageRect(x: 0.25, y: 0.5, width: 0.5, height: 0.5)
        }
    }

    /// Whether the widest letters fit into a line.
    public func canHold(_ text: ItemText?) -> Bool {
        text.map { textArea.width >= Self.leastWidth(for: $0) } ?? true
    }

    private static func leastWidth(for text: ItemText) -> Double { 1.5 * text.size }

    /// Wide enough for the widest letters. The middle stays where it is.
    public func widened(for text: ItemText) -> PageShape {
        guard !canHold(text) else { return self }
        let width = (Self.leastWidth(for: text) + 2 * Self.textMargin.x) / textPart.width
        return resized(
            to: PageRect(x: frame.center.x - width / 2, y: frame.y, width: width, height: frame.height)
        )
    }

    /// Tall enough for a text. `side` is the handle of the side that moves if there isn't enough room.
    public func fitting(textHeight: Double, moving side: ResizeHandle) -> PageShape {
        guard textHeight > textArea.height + 0.001 else { return self }
        let height = (textHeight + 2 * Self.textMargin.y) / textPart.height
        let way = PagePoint(x: 0, y: (height - frame.height) * (side.position.y - 0.5) * 2)
        let goal = frame.point(at: side.position) + way
        return resized(moving: side, to: turn.applied(to: goal))
    }
}

extension ResizeHandle {
    public static let top = ResizeHandle(position: PagePoint(x: 0.5, y: 0))
    public static let bottom = ResizeHandle(position: PagePoint(x: 0.5, y: 1))
}

extension PageConnector {
    private static let textGap = 4.0

    /// The middle of a text of this size, so that it is beside the line. The line would run through it otherwise.
    ///
    /// It is above a flat line, and to the right of a steep one. With right angles, it is where no other part of the line is
    /// in the way.
    public func textCenter(width: Double, height: Double) -> PagePoint {
        let sides = path.sides
        let middle = sides[sides.count / 2]
        let choices = route == .curve ? [middle] : sides.sorted { $0.length > $1.length + 0.001 }
        let places = [1.0, -1].flatMap { direction in
            choices.map { $0.place(for: PagePoint(x: width, y: height), gap: gapToText * direction) }
        }
        let isFree = { (center: PagePoint) in
            // Parts of the line can be nearly as thick as the text.
            let (across, down) = (width + stroke.width, height + stroke.width)
            let box = PageRect(x: center.x - across / 2, y: center.y - down / 2, width: across, height: down)
            return !sides.contains { $0.crosses(box) }
        }
        return places.first(where: isFree) ?? places[0]
    }

    private var gapToText: Double { stroke.width / 2 + Self.textGap }

    /// The label where it belongs, for a connector whose line was different before. A label that other software has put
    /// somewhere else keeps its distance to the middle.
    func placingLabel(as old: PageConnector) -> PageConnector {
        guard let label, let box = label.textBox, let before = old.label?.textBox else { return self }
        let place = old.textCenter(width: before.width, height: before.height)
        guard place.distance(to: before.center) < 0.1 else { return self }
        let way = textCenter(width: box.width, height: box.height) - box.center
        var new = self
        new.label = label.moved(by: .translation(x: way.x, y: way.y))
        return new
    }
}

extension Segment {
    fileprivate var length: Double { start.distance(to: end) }

    /// The middle of a box that is beside the middle of the line. A negative gap leads to the other side.
    fileprivate func place(for size: PagePoint, gap: Double) -> PagePoint {
        let along = (end - start) * (1 / max(length, 0.001))
        var away = PagePoint(x: along.y, y: -along.x)
        if abs(away.x) > 0.9 ? away.x < 0 : away.y > 0 { away = away * -1 }
        let distance = (abs(away.x) * size.x + abs(away.y) * size.y) / 2
        return start + (end - start) * 0.5 + away * (gap < 0 ? gap - distance : gap + distance)
    }

    fileprivate func crosses(_ box: PageRect) -> Bool {
        box.contains(start) || PathData.polygon(box.corners).sides.contains { $0.crosses(self) }
    }
}

extension ItemText {
    /// How high a line is, in sizes of its text.
    public static let lineHeight = 1.25
    /// How far its baseline is below its middle, so that its letters are in the middle.
    public static let baselineShift = 0.35

    /// The box around the lines without any margin. `nil` if there are none.
    public var textBox: PageRect? {
        let boxes = lines.map { line in
            let size = line.size ?? size
            return PageRect(
                x: line.x,
                y: line.baseline - (Self.baselineShift + Self.lineHeight / 2) * size,
                width: line.width,
                height: Self.lineHeight * size
            )
        }
        return boxes.union
    }
}
