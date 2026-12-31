public import NotebookFormat

/// Strokes that leave a layer and strokes that enter it.
///
/// Writing, erasing, moving, and recoloring are all changes of this kind. The inverse is the same change with both lists
/// swapped, so undoing needs nothing but the change itself.
public struct InkChange: Hashable, Sendable {
    /// The position of the layer among the items of the page.
    public let layer: Int
    /// With the places they had before the change, in ascending order.
    public let removed: [Placed<Stroke>]
    /// With the places they have after the change, in ascending order.
    public let inserted: [Placed<Stroke>]

    public init(layer: Int, removed: [Placed<Stroke>], inserted: [Placed<Stroke>]) {
        self.layer = layer
        self.removed = removed.sorted { $0.index < $1.index }
        self.inserted = inserted.sorted { $0.index < $1.index }
    }

    public var inverse: InkChange {
        InkChange(layer: layer, removed: inserted, inserted: removed)
    }

    /// The strokes that look different before and after the change.
    public var strokes: Set<StrokeID> {
        Set((removed + inserted).map(\.element.id))
    }
}

extension InkChange {
    /// Adds a stroke on top of the others.
    public static func adding(_ stroke: Stroke, to layer: InkLayer) -> InkChange {
        adding([stroke], to: layer)
    }

    /// Adds strokes on top of the others, the last one at the top.
    public static func adding(_ strokes: [Stroke], to layer: InkLayer) -> InkChange {
        let placed = strokes.enumerated().map { Placed(index: layer.strokes.count + $0.offset, element: $0.element) }
        return InkChange(layer: layer.index, removed: [], inserted: placed)
    }

    /// Puts other strokes in the place of some, or nothing if the list for a stroke is empty. `nil` if nothing changes.
    public static func replacing(_ replacements: [StrokeID: [Stroke]], in layer: InkLayer) -> InkChange? {
        let (removed, inserted) = layer.strokes.places { replacements[$0.id] }
        return removed.isEmpty ? nil : InkChange(layer: layer.index, removed: removed, inserted: inserted)
    }

    /// The strokes of the layer after the change.
    func applied(to strokes: [Stroke]) throws(OutdatedChangeError) -> [Stroke] {
        try strokes.replacing(removed, with: inserted)
    }
}
