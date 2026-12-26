public import NotebookFormat

/// Strokes that leave a layer and strokes that enter it.
///
/// Writing, erasing, moving, and recoloring are all changes of this kind. The inverse is the same change with both lists
/// swapped, so undoing needs nothing but the change itself.
public struct InkChange: Hashable, Sendable {
    /// A stroke with its place among the strokes of its layer.
    public struct Placed: Hashable, Sendable {
        public let index: Int
        public let stroke: Stroke

        public init(index: Int, stroke: Stroke) {
            self.index = index
            self.stroke = stroke
        }
    }

    /// The position of the layer among the items of the page.
    public let layer: Int
    /// With the places they had before the change, in ascending order.
    public let removed: [Placed]
    /// With the places they have after the change, in ascending order.
    public let inserted: [Placed]

    public init(layer: Int, removed: [Placed], inserted: [Placed]) {
        self.layer = layer
        self.removed = removed.sorted { $0.index < $1.index }
        self.inserted = inserted.sorted { $0.index < $1.index }
    }

    public var inverse: InkChange {
        InkChange(layer: layer, removed: inserted, inserted: removed)
    }

    /// The strokes that look different before and after the change.
    public var strokes: Set<StrokeID> {
        Set((removed + inserted).map(\.stroke.id))
    }
}

extension InkChange {
    /// Adds a stroke on top of the others.
    public static func adding(_ stroke: Stroke, to layer: InkLayer) -> InkChange {
        adding([stroke], to: layer)
    }

    /// Adds strokes on top of the others, the last one at the top.
    public static func adding(_ strokes: [Stroke], to layer: InkLayer) -> InkChange {
        let placed = strokes.enumerated().map { Placed(index: layer.strokes.count + $0.offset, stroke: $0.element) }
        return InkChange(layer: layer.index, removed: [], inserted: placed)
    }

    /// Puts other strokes in the place of some, or nothing if the list for a stroke is empty. `nil` if nothing changes.
    public static func replacing(_ replacements: [StrokeID: [Stroke]], in layer: InkLayer) -> InkChange? {
        var removed: [Placed] = []
        var inserted: [Placed] = []
        var index = 0
        for (oldIndex, stroke) in layer.strokes.enumerated() {
            guard let new = replacements[stroke.id] else {
                index += 1
                continue
            }
            removed.append(Placed(index: oldIndex, stroke: stroke))
            for stroke in new {
                inserted.append(Placed(index: index, stroke: stroke))
                index += 1
            }
        }
        return removed.isEmpty ? nil : InkChange(layer: layer.index, removed: removed, inserted: inserted)
    }
}

/// A change doesn't fit the page, because the page has been replaced since.
struct OutdatedChangeError: Error {}

extension InkChange {
    /// The strokes of the layer after the change.
    func applied(to strokes: [Stroke]) throws(OutdatedChangeError) -> [Stroke] {
        var strokes = strokes
        for placed in removed.reversed() {
            guard strokes.indices.contains(placed.index), strokes[placed.index] == placed.stroke else {
                throw OutdatedChangeError()
            }
            strokes.remove(at: placed.index)
        }
        for placed in inserted {
            guard placed.index <= strokes.count else { throw OutdatedChangeError() }
            strokes.insert(placed.stroke, at: placed.index)
        }
        return strokes
    }
}
