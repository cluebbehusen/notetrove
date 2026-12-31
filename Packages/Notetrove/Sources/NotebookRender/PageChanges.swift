public import NotebookFormat

extension PageContents {
    /// The strokes, shapes, connectors, and groups that differ from an earlier state of the page, or `nil` if anything else
    /// differs too.
    ///
    /// Drawing their places again is much quicker than drawing the whole page. It isn't enough if the order of the items
    /// has changed.
    public func changes(since old: PageContents) -> PageSelection? {
        guard old.isCanvas == isCanvas, old.width == width, old.height == height, old.background == background,
            old.damage == damage
        else {
            return nil
        }
        let before = Dictionary(old.items.map { ($0.id, $0) }) { first, _ in first }
        let after = Dictionary(items.map { ($0.id, $0) }) { first, _ in first }
        guard old.items.map(\.id).filter({ after[$0] != nil }) == items.map(\.id).filter({ before[$0] != nil }) else {
            return nil
        }
        var changed = PageSelection()
        for id in Set(before.keys).union(after.keys) {
            switch (before[id], after[id]) {
            case (.ink(let old)?, .ink(let new)?) where old.isLike(new):
                changed.strokes.formUnion(new.changes(since: old))
            case (.shape?, .shape?), (.connector?, .connector?), (.group?, .group?), (.shape?, nil), (nil, .shape?),
                (.connector?, nil), (nil, .connector?), (.group?, nil), (nil, .group?):
                if before[id] != after[id] { changed.items.insert(id) }
            default:
                if before[id] != after[id] { return nil }
            }
        }
        return changed
    }
}

extension InkLayer {
    /// Whether nothing but the strokes differs. The place among the items changes when a shape is added below.
    fileprivate func isLike(_ other: InkLayer) -> Bool {
        isMultiplied == other.isMultiplied && isForHighlights == other.isForHighlights && isLocked == other.isLocked
    }

    fileprivate func changes(since old: InkLayer) -> Set<StrokeID> {
        strokes.difference(from: old.strokes).reduce(into: []) { ids, change in
            switch change {
            case .insert(_, let stroke, _), .remove(_, let stroke, _): ids.insert(stroke.id)
            }
        }
    }
}
