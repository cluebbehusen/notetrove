public import NotebookFormat
import NotebookGeometry

/// Moves a selection from one page to another.
public struct PageTransfer: Sendable {
    public let change: NotebookChange
    /// What the strokes and shapes are called on their new page. Some ids can be taken there.
    private let strokes: [StrokeID: StrokeID]
    private let items: [ItemID: ItemID]

    /// `place` leads from the old page to the new one. `nil` if there is nothing to move, or no layer for the strokes.
    public init?(
        of selection: PageSelection,
        from source: LoadedPage,
        to target: LoadedPage,
        place: PageTransform
    ) {
        guard source.page.id != target.page.id else { return nil }
        var strokes: [StrokeID: StrokeID] = [:]
        var ink: [ContentChange] = []
        // Highlights go below the writing if both have to share a layer.
        for isHighlight in [false, true] {
            let layers = source.editableLayers.filter { $0.isForHighlights == isHighlight }
            let leaving = layers.flatMap(\.strokes).filter { selection.strokes.contains($0.id) }
            guard !leaving.isEmpty else { continue }
            let arriving = leaving.map { stroke in
                let id = target.freeID(for: stroke.id, besides: Set(strokes.values))
                strokes[stroke.id] = id
                return (id == stroke.id ? stroke : stroke.copy(as: id)).moved(by: place)
            }
            guard let addition = target.adding(arriving, forHighlights: isHighlight) else { return nil }
            ink.append(addition)
        }
        let taken = Set(target.contents.items.flatMap(\.nested).map(\.id))
        let leaving = source.editableItems.filter { selection.items.contains($0.id) }
        let names = Dictionary(
            uniqueKeysWithValues: leaving.flatMap(\.nested).map { ($0.id, taken.contains($0.id) ? ItemID() : $0.id) }
        )
        let removed = source.changes(of: selection, strokes: { _ in [] }, items: { _ in [] })
        guard !removed.isEmpty else { return nil }
        var newIDs = StrokeNames(on: target, besides: Set(strokes.values))
        let items = leaving.compactMap { item in
            let moved = item.moved(by: place, with: Set(names.keys))
            return moved.copy(as: names[item.id, default: item.id], renaming: names) { newIDs.next() }.json
        }
        let inserted = ink + (items.isEmpty ? [] : [.items(.adding(items, to: target))])
        change = .contents([source.page.id: removed, target.page.id: inserted])
        self.strokes = strokes
        self.items = names
    }

    /// The same strokes and shapes on their new page.
    public func arrived(_ selection: PageSelection) -> PageSelection {
        PageSelection(
            strokes: Set(selection.strokes.compactMap { strokes[$0] }),
            items: Set(selection.items.compactMap { items[$0] })
        )
    }
}

extension Stroke {
    public func moved(by place: PageTransform) -> Stroke {
        var stroke = self
        stroke.transform = stroke.transform.followed(by: place)
        return stroke
    }
}

extension LoadedPage {
    /// The same id if it is free on this page, and another one otherwise. An erased stroke still has its id, or the new
    /// one would be erased by the next merge.
    public func freeID(for id: StrokeID, besides others: Set<StrokeID> = []) -> StrokeID {
        let taken = takenStrokeIDs.union(others)
        var id = id
        while taken.contains(id) {
            id = .random()
        }
        return id
    }

    /// Also of strokes that were erased, or a new one would be erased by the next merge.
    fileprivate var takenStrokeIDs: Set<StrokeID> {
        Self.strokeIDs(in: contents.items).union(page.erasedStrokes)
    }

    private static func strokeIDs(in items: [PageItem]) -> Set<StrokeID> {
        items.reduce(into: []) { ids, item in
            switch item {
            case .ink(let layer): ids.formUnion(layer.strokes.map(\.id))
            case .group(let group): ids.formUnion(strokeIDs(in: group.items))
            default: break
            }
        }
    }
}

/// Gives new strokes ids that no other stroke of the page has or had. Two strokes with the same id would damage the page.
public struct StrokeNames {
    private var taken: Set<StrokeID>

    public init(on page: LoadedPage, besides others: Set<StrokeID> = []) {
        taken = page.takenStrokeIDs.union(others)
    }

    public mutating func next() -> StrokeID {
        var id = StrokeID.random()
        while !taken.insert(id).inserted {
            id = .random()
        }
        return id
    }
}

extension StrokeID {
    public static func random() -> StrokeID {
        StrokeID(value: .random(in: 1 ... .max))
    }
}
