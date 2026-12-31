public import NotebookFormat

/// Items that leave a page and items that enter it, such as shapes. Strokes are changed with `InkChange`.
public struct ItemChange: Hashable, Sendable {
    /// With the places they had before the change, in ascending order.
    public let removed: [Placed<JSONValue>]
    /// With the places they have after the change, in ascending order.
    public let inserted: [Placed<JSONValue>]

    init(removed: [Placed<JSONValue>], inserted: [Placed<JSONValue>]) {
        self.removed = removed
        self.inserted = inserted
    }

    public var inverse: ItemChange {
        ItemChange(removed: inserted, inserted: removed)
    }

    /// Puts other items in the place of some, or nothing if the list for an item is empty. `nil` if nothing changes.
    public static func replacing(_ replacements: [ItemID: [JSONValue]], on page: LoadedPage) -> ItemChange? {
        let (removed, inserted) = page.page.items.places { item in
            item.object?["id"]?.string.flatMap(ItemID.init).flatMap { replacements[$0] }
        }
        return removed.isEmpty ? nil : ItemChange(removed: removed, inserted: inserted)
    }

    public static func adding(_ items: [PageItem], to page: LoadedPage) -> ItemChange {
        adding(items.compactMap(\.fields), to: page)
    }

    /// Adds items on top of the other shapes. They lie directly below the ink, because a fill would cover writing.
    public static func adding(_ items: [JSONValue], to page: LoadedPage) -> ItemChange {
        let ink = page.contents.items.firstIndex { if case .ink = $0 { true } else { false } }
        let start = ink ?? page.contents.items.count
        return ItemChange(
            removed: [],
            inserted: items.enumerated().map { Placed(index: start + $0.offset, element: $0.element) }
        )
    }
}

extension LoadedPage {
    /// Adds strokes where they can be seen. `nil` if every layer of the page is locked.
    ///
    /// Other software can have put shapes above all ink. A new layer is needed then.
    public func adding(_ strokes: [Stroke], forHighlights isHighlight: Bool) -> ContentChange? {
        guard let layer = layer(forHighlights: isHighlight) ?? editableLayers.last else { return nil }
        let isCovered = contents.items.dropFirst(layer.index + 1).contains { item in
            if case .ink = item { false } else { true }
        }
        guard isCovered else { return .ink(.adding(strokes, to: layer)) }
        let new = Page.inkLayer(forHighlights: isHighlight, strokes: strokes)
        return .items(ItemChange(removed: [], inserted: [Placed(index: contents.items.count, element: new)]))
    }
}

/// One of the changes that together are a step.
public enum ContentChange: Hashable, Sendable {
    case ink(InkChange)
    case items(ItemChange)

    public var inverse: ContentChange {
        switch self {
        case .ink(let change): .ink(change.inverse)
        case .items(let change): .items(change.inverse)
        }
    }

    /// Whether something leaves the page.
    var removes: Bool {
        switch self {
        case .ink(let change): !change.removed.isEmpty
        case .items(let change): !change.removed.isEmpty
        }
    }

    /// Whether something enters the page.
    var inserts: Bool { inverse.removes }
}
