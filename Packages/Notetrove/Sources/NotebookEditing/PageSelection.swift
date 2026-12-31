public import NotebookFormat
import NotebookGeometry

extension LoadedPage {
    /// What a tap selects: the topmost shape or connector whose line is there, or else the smallest shape around the point.
    public func item(at point: PagePoint, radius: Double) -> PageItem? {
        let items = editableItems
        if let touched = items.last(where: { $0.trace?.isTouched(from: point, to: point, radius: radius) == true }) {
            return touched
        }
        return items.compactMap(\.shape).filter { ItemTrace($0).contains(point) }
            .min { $0.frame.area < $1.frame.area }.map(PageItem.shape)
    }

    /// What is left of a selection after the page has changed.
    public func existing(_ selection: PageSelection) -> PageSelection {
        PageSelection(
            strokes: selection.strokes.intersection(editableLayers.flatMap(\.strokes).map(\.id)),
            items: selection.items.intersection(editableItems.map(\.id))
        )
    }

    /// Also what lies completely inside of the selected shapes, as if it was drawn on them, and connectors between them.
    public func includingContents(of selection: PageSelection) -> PageSelection {
        let items = editableItems
        let holders = items.compactMap(\.shape).filter { selection.items.contains($0.id) }.map(ItemTrace.init)
        guard !holders.isEmpty else { return selection }
        let strokes = editableLayers.flatMap(\.strokes).filter { stroke in
            guard !selection.strokes.contains(stroke.id) else { return false }
            let near = stroke.visibleStart.map { start in holders.filter { $0.contains(start) } } ?? holders
            guard !near.isEmpty else { return false }
            let trace = StrokeTrace(stroke)
            return near.contains { $0.contains(trace) }
        }
        var all = PageSelection(
            strokes: selection.strokes.union(strokes.map(\.id)),
            items: selection.items.union(items.filter { isInside($0, holders) }.map(\.id))
        )
        all.items.formUnion(
            items.compactMap(\.connector).filter { connects($0, all.items, holders) }.map(\.id)
        )
        return all
    }

    private func isInside(_ item: PageItem, _ holders: [ItemTrace]) -> Bool {
        // What a connector is attached to decides about it, and not where it runs.
        guard item.connector?.items.isEmpty != false, let trace = item.trace else { return false }
        return holders.contains { $0.contains(trace) }
    }

    /// Whether everything that a connector is attached to is among these items, and its free end inside of one.
    private func connects(_ connector: PageConnector, _ items: Set<ItemID>, _ holders: [ItemTrace]) -> Bool {
        let isFreeOutside = [connector.from, connector.to].contains { end in
            if case .free(let point) = end { !holders.contains { $0.contains(point) } } else { false }
        }
        return !connector.items.isEmpty && connector.items.isSubset(of: items) && !isFreeOutside
    }

    /// The box around everything in a selection.
    public func bounds(of selection: PageSelection) -> PageRect? {
        let boxes = boxes(of: selection)
        return boxes.dropFirst().reduce(boxes.first) { $0?.union($1) }
    }

    /// The boxes around everything in a selection, one by one.
    public func boxes(of selection: PageSelection) -> [PageRect] {
        let strokes = editableLayers.flatMap(\.strokes).filter { selection.strokes.contains($0.id) }
        let items = editableItems.filter { selection.items.contains($0.id) }
        return strokes.compactMap { StrokeTrace($0).bounds } + items.compactMap(\.shape).map(\.drawnBounds)
            + items.compactMap(\.connector).map(\.bounds)
    }

    /// The boxes around everything that can be seen of a selection. The one around a connector can be mostly empty.
    public func visibleBoxes(of selection: PageSelection) -> [PageRect] {
        let connectors = editableItems.compactMap(\.connector).filter { selection.items.contains($0.id) }
        let rest = PageSelection(
            strokes: selection.strokes,
            items: selection.items.subtracting(connectors.map(\.id))
        )
        return boxes(of: rest) + connectors.flatMap(\.sideBoxes)
    }

    /// Puts others in the place of the selected strokes and items, or nothing where the list is empty. Connectors follow.
    /// There are no changes if everything stays the same.
    public func changes(
        of selection: PageSelection,
        strokes: (Stroke) -> [Stroke],
        items: (PageItem) -> [PageItem]
    ) -> [ContentChange] {
        let ink = editableLayers.compactMap { layer in
            let selected = layer.strokes.filter { selection.strokes.contains($0.id) }
            let new: [StrokeID: [Stroke]] = selected.reduce(into: [:]) { changed, stroke in
                let strokes = strokes(stroke)
                if strokes != [stroke] { changed[stroke.id] = strokes }
            }
            return InkChange.replacing(new, in: layer)
        }
        let selected = editableItems.filter { selection.items.contains($0.id) }
        let old = contents.items.reduce(into: [:]) { $0[$1.id] = [$1] }
        let new = connecting(selected.reduce(into: [:]) { $0[$1.id] = items($1) }).filter { $0.value != old[$0.key] }
        // Items come last, because layers of ink are found by their place among them.
        return ink.map(ContentChange.ink)
            + [ItemChange.replacing(new.mapValues { $0.compactMap(\.fields) }, on: self)].compactMap(\.self)
            .map(ContentChange.items)
    }

    /// Moves a selection on its page.
    public func moving(_ selection: PageSelection, by place: PageTransform) -> [ContentChange] {
        changes(
            of: selection,
            strokes: { [$0.moved(by: place)] },
            items: { [$0.moved(by: place, with: selection.items)] }
        )
    }
}

extension Stroke {
    /// Where the stroke begins. `nil` if a part was erased, because that place may no longer be visible.
    fileprivate var visibleStart: PagePoint? {
        mask == nil ? points.first.map { transform.applied(to: PagePoint(x: $0.x, y: $0.y)) } : nil
    }
}

extension PageRect {
    var area: Double { width * height }
}
