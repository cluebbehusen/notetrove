public import NotebookFormat

/// Moves strokes from one page to another.
public struct InkTransfer: Sendable {
    public let change: NotebookChange
    /// The strokes on their new page. Some can have got another id.
    public let strokes: Set<StrokeID>

    /// `place` puts a stroke where it belongs on the other page. `nil` if there is nothing to move, or no layer for it.
    public init?(
        of ids: Set<StrokeID>,
        from source: LoadedPage,
        to target: LoadedPage,
        place: (Stroke) -> Stroke
    ) {
        guard source.page.id != target.page.id else { return nil }
        var removed: [InkChange] = []
        var arriving: [Int: [Stroke]] = [:]
        var strokes: Set<StrokeID> = []
        for layer in source.editableLayers {
            let leaving = layer.strokes.filter { ids.contains($0.id) }
            guard let change = InkChange.replacing(leaving.reduce(into: [:]) { $0[$1.id] = [] }, in: layer) else {
                continue
            }
            guard let goal = target.layer(forHighlights: layer.isForHighlights) ?? target.editableLayers.last else {
                return nil
            }
            removed.append(change)
            for stroke in leaving {
                let id = target.freeID(for: stroke.id, besides: strokes)
                strokes.insert(id)
                arriving[goal.index, default: []].append(place(id == stroke.id ? stroke : stroke.copy(as: id)))
            }
        }
        guard !removed.isEmpty else { return nil }
        let inserted = target.editableLayers.compactMap { layer in
            arriving[layer.index].map { InkChange.adding($0, to: layer) }
        }
        change = .ink([source.page.id: removed, target.page.id: inserted])
        self.strokes = strokes
    }
}

extension LoadedPage {
    /// The same id if it is free on this page, and another one otherwise. An erased stroke still has its id, or the new
    /// one would be erased by the next merge.
    public func freeID(for id: StrokeID, besides others: Set<StrokeID> = []) -> StrokeID {
        let taken = Self.strokeIDs(in: contents.items).union(page.erasedStrokes).union(others)
        var id = id
        while taken.contains(id) {
            id = .random()
        }
        return id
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

extension StrokeID {
    public static func random() -> StrokeID {
        StrokeID(value: .random(in: 1 ... .max))
    }
}
