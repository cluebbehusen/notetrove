public import NotebookFormat
import NotebookGeometry

extension LoadedPage {
    /// What a tap selects: the topmost shape or connector whose line is there, or else the smallest shape around the point.
    public func item(at point: PagePoint, radius: Double) -> PageItem? {
        let items = selectableItems.map { (item: $0, trace: ItemTrace($0)) }
        let touched = items.last { item, trace in
            trace.isTouched(from: point, to: point, radius: radius)
                || item.connector?.label?.textBox?.contains(point) == true
        }
        if let touched {
            return touched.item
        }
        return items.filter { $0.trace.contains(point) }.map(\.item)
            .min { ($0.bounds?.area ?? 0) < ($1.bounds?.area ?? 0) }
    }

    /// What is left of a selection after the page has changed.
    public func existing(_ selection: PageSelection) -> PageSelection {
        PageSelection(
            strokes: selection.strokes.intersection(editableLayers.flatMap(\.strokes).map(\.id)),
            items: selection.items.intersection(selectableItems.map(\.id))
        )
    }

    /// Also what lies completely inside of the selected shapes, as if it was drawn on them, and connectors between them.
    public func includingContents(of selection: PageSelection) -> PageSelection {
        let items = editableItems
        let holders = items.filter { selection.items.contains($0.id) }.flatMap(\.nested).compactMap(\.shape)
            .map(ItemTrace.init)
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
        let nested = nestedIDs(of: all)
        all.items.formUnion(items.compactMap(\.connector).filter { connects($0, nested, holders) }.map(\.id))
        return all
    }

    private func isInside(_ item: PageItem, _ holders: [ItemTrace]) -> Bool {
        // What a connector is attached to decides about it, and not where it runs.
        guard item.connector?.items.isEmpty != false else { return false }
        let trace = ItemTrace(item)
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
        boxes(of: selection).union
    }

    /// The boxes around everything in a selection, one by one.
    public func boxes(of selection: PageSelection) -> [PageRect] {
        let strokes = editableLayers.flatMap(\.strokes).filter { selection.strokes.contains($0.id) }
        let items = selectableItems.filter { selection.items.contains($0.id) }
        return strokes.compactMap { StrokeTrace($0).bounds } + items.compactMap(\.bounds)
    }

    /// The boxes around everything that can be seen of a selection. Those around a connector, a group, or its ink can be
    /// mostly empty.
    public func visibleBoxes(of selection: PageSelection) -> [PageRect] {
        let parts = selectableItems.filter { selection.items.contains($0.id) }.flatMap(\.nested)
        return boxes(of: PageSelection(strokes: selection.strokes))
            + parts.flatMap { part -> [PageRect] in
                switch part {
                case .connector(let connector): connector.sideBoxes
                case .shape(let shape): [shape.drawnBounds]
                case .ink(let layer): layer.strokes.compactMap { StrokeTrace($0).bounds }
                case .group, .other: []
                }
            }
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
            + [ItemChange.replacing(new.mapValues { $0.compactMap(\.json) }, on: self)].compactMap(\.self)
            .map(ContentChange.items)
    }

    /// Moves a selection on its page.
    public func moving(_ selection: PageSelection, by place: PageTransform) -> [ContentChange] {
        let others = nestedIDs(of: selection)
        return changes(
            of: selection,
            strokes: { [$0.moved(by: place)] },
            items: { [$0.moved(by: place, with: others)] }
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
