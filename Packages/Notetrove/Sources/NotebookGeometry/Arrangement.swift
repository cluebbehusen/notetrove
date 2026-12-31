public import NotebookFormat

/// Where several things line up.
public enum ShapeAlignment: CaseIterable, Sendable {
    case left, center, right, top, middle, bottom
}

public enum ShapeAxis: CaseIterable, Sendable {
    case horizontal, vertical
}

extension [PageRect] {
    /// How far each box has to move until all of them line up with the outermost one, or with the middle of all. Only what
    /// is in the area counts, because a small box could follow a large one out of it otherwise. `nil` for a canvas.
    public func distances(toAlign alignment: ShapeAlignment, in area: PageRect?) -> [PagePoint] {
        guard let all = area.map({ union?.intersection($0) }) ?? union else {
            return map { _ in PagePoint(x: 0, y: 0) }
        }
        return map { box in
            switch alignment {
            case .left: PagePoint(x: all.x - box.x, y: 0)
            case .center: PagePoint(x: all.center.x - box.center.x, y: 0)
            case .right: PagePoint(x: all.x + all.width - box.x - box.width, y: 0)
            case .top: PagePoint(x: 0, y: all.y - box.y)
            case .middle: PagePoint(x: 0, y: all.center.y - box.center.y)
            case .bottom: PagePoint(x: 0, y: all.y + all.height - box.y - box.height)
            }
        }
    }

    /// How far each box has to move until the gaps between them are equal. The outermost ones stay.
    ///
    /// If there is no room for gaps, their middles get equal distances, as far as no box leaves the box around all. It could
    /// leave the page otherwise.
    public func distances(toDistribute axis: ShapeAxis) -> [PagePoint] {
        let boxes = map { axis == .horizontal ? $0 : $0.mirrored }
        let order = boxes.indices.sorted { boxes[$0].center.x < boxes[$1].center.x }
        guard let all = boxes.union, let first = order.first, let last = order.last, count > 1 else {
            return map { _ in PagePoint(x: 0, y: 0) }
        }
        let gap = (all.width - boxes.reduce(0) { $0 + $1.width }) / Double(count - 1)
        let step = (boxes[last].center.x - boxes[first].center.x) / Double(count - 1)
        var place = all.x
        var distances = [PagePoint](repeating: PagePoint(x: 0, y: 0), count: count)
        for (number, index) in order.enumerated() {
            let middle = boxes[first].center.x + step * Double(number) - boxes[index].width / 2
            let goal = gap >= 0 ? place : Swift.min(Swift.max(middle, all.x), all.x + all.width - boxes[index].width)
            let distance = PagePoint(x: goal - boxes[index].x, y: 0)
            distances[index] = axis == .horizontal ? distance : distance.mirrored
            place += boxes[index].width + gap
        }
        return distances
    }
}

// Everything is computed from left to right. Mirrored, it goes from top to bottom.

extension PagePoint {
    var mirrored: PagePoint { PagePoint(x: y, y: x) }
}

extension PageRect {
    var mirrored: PageRect { PageRect(x: y, y: x, width: height, height: width) }
}
