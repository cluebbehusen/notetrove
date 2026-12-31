/// Some of the strokes and items of a page.
public struct PageSelection: Hashable, Sendable {
    public var strokes: Set<StrokeID>
    public var items: Set<ItemID>

    public init(strokes: Set<StrokeID> = [], items: Set<ItemID> = []) {
        self.strokes = strokes
        self.items = items
    }

    public var isEmpty: Bool { strokes.isEmpty && items.isEmpty }

    public func union(_ other: PageSelection) -> PageSelection {
        PageSelection(strokes: strokes.union(other.strokes), items: items.union(other.items))
    }

    public func subtracting(_ other: PageSelection) -> PageSelection {
        PageSelection(strokes: strokes.subtracting(other.strokes), items: items.subtracting(other.items))
    }
}

extension PageContents {
    /// Only these strokes and items.
    public func keeping(_ selection: PageSelection) -> PageContents {
        filtered(strokes: { selection.strokes.contains($0.id) }, items: { selection.items.contains($0) })
    }

    /// Everything but these strokes and items.
    public func removing(_ selection: PageSelection) -> PageContents {
        selection.isEmpty
            ? self : filtered(strokes: { !selection.strokes.contains($0.id) }, items: { !selection.items.contains($0) })
    }

    private func filtered(strokes: (Stroke) -> Bool, items: (ItemID) -> Bool) -> PageContents {
        replacingItems(
            with: self.items.compactMap { item in
                guard case .ink(var layer) = item else { return items(item.id) ? item : nil }
                layer.strokes = layer.strokes.filter(strokes)
                return .ink(layer)
            }
        )
    }
}
