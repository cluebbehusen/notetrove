public import NotebookFormat
public import NotebookGeometry

extension LoadedPage {
    // MARK: Places

    /// Shapes and groups that move on their own when a selection is arranged. What is inside of one moves with it.
    public func units(of selection: PageSelection) -> [PageItem] {
        let items = editableItems.filter { selection.items.contains($0.id) && $0.connector == nil }
        let inside = items.reduce(into: Set<ItemID>()) { ids, item in
            ids.formUnion(includingContents(of: PageSelection(items: [item.id])).items.subtracting([item.id]))
        }
        return items.filter { !inside.contains($0.id) }
    }

    /// Finds places next to everything that isn't in a selection. Connectors follow anyway.
    public func guides(besides selection: PageSelection) -> Guides {
        Guides(
            selectableItems.filter { !selection.items.contains($0.id) }.compactMap(\.outlineBounds)
        )
    }

    /// `all` is what belongs to the selection. Other things can lie inside of its shapes, too.
    public func aligning(
        _ selection: PageSelection,
        with all: PageSelection,
        _ alignment: ShapeAlignment
    ) -> [ContentChange] {
        let area = PageRect(x: 0, y: 0, width: page.width, height: page.height)
        return moving(units(of: selection), with: all) { $0.distances(toAlign: alignment, in: area) }
    }

    public func distributing(
        _ selection: PageSelection,
        with all: PageSelection,
        _ axis: ShapeAxis
    ) -> [ContentChange] {
        moving(units(of: selection), with: all) { $0.distances(toDistribute: axis) }
    }

    private func moving(
        _ units: [PageItem],
        with known: PageSelection,
        by distances: ([PageRect]) -> [PagePoint]
    ) -> [ContentChange] {
        let placed = units.compactMap { unit in unit.outlineBounds.map { (unit: unit, box: $0) } }
        var all = PageSelection()
        var strokes: [StrokeID: PageTransform] = [:]
        var items: [ItemID: PageTransform] = [:]
        for (place, distance) in zip(placed, distances(placed.map(\.box))) where distance != PagePoint(x: 0, y: 0) {
            let transform = PageTransform.translation(x: distance.x, y: distance.y)
            let contents = includingContents(of: PageSelection(items: [place.unit.id]))
            for stroke in contents.strokes.intersection(known.strokes) { strokes[stroke] = transform }
            for item in contents.items.intersection(known.items) { items[item] = transform }
        }
        all.strokes = Set(strokes.keys)
        all.items = Set(items.keys)
        let nested = nestedIDs(of: all)
        return changes(
            of: all,
            strokes: { [$0.moved(by: strokes[$0.id, default: .identity])] },
            items: { [$0.moved(by: items[$0.id, default: .identity], with: nested)] }
        )
    }

    // MARK: Order

    /// Moves items above or below all others. They stay below the ink.
    public func ordering(_ selection: PageSelection, toFront isFront: Bool) -> [ContentChange] {
        let ids = selection.items.intersection(editableItems.map(\.id))
        let places = contents.items.enumerated().filter { ids.contains($0.element.id) }.map(\.offset)
        let rest = contents.items.filter { !ids.contains($0.id) }
        let isInk = rest.map { if case .ink = $0 { true } else { false } }
        // Other software can have put shapes above the ink.
        let front = max(isInk.firstIndex(of: true) ?? rest.count, (isInk.lastIndex(of: false) ?? -1) + 1)
        let start = isFront ? front : 0
        let goals = places.indices.map { start + $0 }
        guard goals != places else { return [] }
        let elements = places.map { page.items[$0] }
        return [
            .items(
                ItemChange(
                    removed: zip(places, elements).map { Placed(index: $0, element: $1) },
                    inserted: zip(goals, elements).map { Placed(index: $0, element: $1) }
                )
            )
        ]
    }

    /// Gives shapes a fill. One that had none goes below what is inside of it, because the fill would cover that.
    public func filling(_ selection: PageSelection, with color: PageColor?) -> [ContentChange] {
        let selected = contents.items.indices.filter { index in
            let item = contents.items[index]
            return selection.items.contains(item.id) && !item.isLocked && item.filled(color) != item
        }
        var order = Array(contents.items.indices)
        for index in selected where color != nil && contents.items[index].shape?.fill == nil {
            let inside = itemsInside(contents.items[index])
            let place = order.firstIndex(of: index) ?? 0
            if let lowest = order[..<place].firstIndex(where: { inside.contains(contents.items[$0].id) }) {
                order.insert(order.remove(at: place), at: lowest)
            }
        }
        guard !selected.isEmpty else { return [] }
        let inserted = order.enumerated().filter { selected.contains($0.element) }.compactMap { place, index in
            contents.items[index].filled(color).json.map { Placed(index: place, element: $0) }
        }
        let removed = selected.map { Placed(index: $0, element: page.items[$0]) }
        return [.items(ItemChange(removed: removed, inserted: inserted))]
    }

    /// Everything that a fill would cover completely, locked or not, and the lines that lead there.
    private func itemsInside(_ shape: PageItem) -> Set<ItemID> {
        let trace = ItemTrace(shape)
        let inside = contents.items.filter { $0.id != shape.id && $0.bounds != nil && trace.contains(ItemTrace($0)) }
        let ids = Set(inside.map(\.id))
        let lines = contents.items.compactMap(\.connector).filter { !$0.items.isDisjoint(with: ids) }
        return ids.union(lines.map(\.id))
    }

    // MARK: Locks

    /// A locked item can only be unlocked.
    public func locking(_ selection: PageSelection, _ isLocked: Bool) -> [ContentChange] {
        let items = selectableItems.filter { selection.items.contains($0.id) && $0.isLocked != isLocked }
        let new = items.reduce(into: [:]) { $0[$1.id] = [$1.locked(isLocked).json].compactMap(\.self) }
        return [ItemChange.replacing(new, on: self)].compactMap(\.self).map(ContentChange.items)
    }

    // MARK: Groups

    /// Whether there are at least two things to put together.
    public func canGroup(_ selection: PageSelection) -> Bool {
        let items = editableItems.filter { selection.items.contains($0.id) }
        return items.count + (looseStrokes(in: selection).isEmpty ? 0 : 1) > 1 && !items.isEmpty
    }

    /// Strokes that aren't inside of a selected shape. The others belong to their shape without being in its group, and
    /// can still be erased.
    private func looseStrokes(in selection: PageSelection) -> Set<StrokeID> {
        selection.strokes.subtracting(includingContents(of: PageSelection(items: selection.items)).strokes)
    }

    /// Puts items and loose strokes into a group, which takes the place of the topmost item.
    public func grouping(_ selection: PageSelection) -> (changes: [ContentChange], group: ItemID)? {
        let ids = selection.items.intersection(editableItems.map(\.id))
        let members = zip(contents.items, page.items).filter { ids.contains($0.0.id) }
        guard canGroup(selection), let top = members.last?.0.id else { return nil }
        let loose = looseStrokes(in: selection)
        var newIDs = StrokeNames(on: self)
        let layers = [true, false].compactMap { isHighlight -> JSONValue? in
            // The old ids count as erased from now on.
            let strokes = editableLayers.filter { $0.isForHighlights == isHighlight }.flatMap(\.strokes)
                .filter { loose.contains($0.id) }.map { $0.copy(as: newIDs.next()) }
            return strokes.isEmpty ? nil : Page.inkLayer(forHighlights: isHighlight, strokes: strokes)
        }
        let id = ItemID()
        var replacements = ids.reduce(into: [:]) { $0[$1] = [JSONValue]() }
        replacements[top] = [PageGroup.json(id: id, members: members.map(\.1) + layers)]
        let ink = changes(of: PageSelection(strokes: loose), strokes: { _ in [] }, items: { [$0] })
        let items = [ItemChange.replacing(replacements, on: self)].compactMap(\.self).map(ContentChange.items)
        return (ink + items, id)
    }

    /// Puts the members of a group in its place, and its strokes back to the others.
    public func ungrouping(_ id: ItemID) -> (changes: [ContentChange], members: PageSelection)? {
        guard case .group(let group)? = editableItems.first(where: { $0.id == id }) else { return nil }
        let known = zip(group.items, group.members).filter { item, _ in if case .ink = item { false } else { true } }
        var members = PageSelection(items: Set(known.map(\.0.id)))
        let items = known.map(\.1)
        var newIDs = StrokeNames(on: self)
        var ink: [ContentChange] = []
        // Highlights go below the writing if both have to share a layer.
        for isHighlight in [false, true] {
            let strokes = group.items.flatMap { item -> [Stroke] in
                guard case .ink(let layer) = item, layer.isForHighlights == isHighlight else { return [] }
                return layer.strokes.map { $0.copy(as: newIDs.next()) }
            }
            guard !strokes.isEmpty else { continue }
            guard let addition = adding(strokes, forHighlights: isHighlight) else { return nil }
            members.strokes.formUnion(strokes.map(\.id))
            ink.append(addition)
        }
        let replaced = [ItemChange.replacing([id: items], on: self)].compactMap(\.self).map(ContentChange.items)
        return (ink + replaced, members)
    }
}
