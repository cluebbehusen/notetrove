public import NotebookFormat
import NotebookGeometry

extension LoadedPage {
    /// The shapes that can be changed, from bottom to top.
    ///
    /// A connector has to follow a shape that it is attached to, which this version can't do yet.
    public var editableShapes: [PageShape] {
        let attached = attachedItems(in: contents.items)
        return contents.items.compactMap { item in
            guard case .shape(let shape) = item, !shape.isLocked, !attached.contains(shape.id) else { return nil }
            return shape
        }
    }

    private func attachedItems(in items: [PageItem]) -> Set<ItemID> {
        items.reduce(into: []) { ids, item in
            switch item {
            case .connector(let connector):
                for case .attached(let id, _) in [connector.from, connector.to] { ids.insert(id) }
            case .group(let group): ids.formUnion(attachedItems(in: group.items))
            case .ink, .shape, .other: break
            }
        }
    }

    /// The shape that a tap selects: the topmost whose line is there, or else the smallest one around the point.
    public func shape(at point: PagePoint, radius: Double) -> PageShape? {
        let shapes = editableShapes.map { (shape: $0, trace: ShapeTrace($0)) }
        if let touched = shapes.last(where: { $0.trace.isTouched(from: point, to: point, radius: radius) }) {
            return touched.shape
        }
        return shapes.filter { $0.trace.contains(point) }
            .min { $0.shape.frame.area < $1.shape.frame.area }?.shape
    }

    /// What is left of a selection after the page has changed.
    public func existing(_ selection: PageSelection) -> PageSelection {
        PageSelection(
            strokes: selection.strokes.intersection(editableLayers.flatMap(\.strokes).map(\.id)),
            items: selection.items.intersection(editableShapes.map(\.id))
        )
    }

    /// Also what lies completely inside of the selected shapes. It moves with them, as if it was written on them.
    public func includingContents(of selection: PageSelection) -> PageSelection {
        let shapes = editableShapes
        let holders = shapes.filter { selection.items.contains($0.id) }.map(ShapeTrace.init)
        guard !holders.isEmpty else { return selection }
        let strokes = editableLayers.flatMap(\.strokes).filter { stroke in
            guard !selection.strokes.contains(stroke.id) else { return false }
            let near = stroke.visibleStart.map { start in holders.filter { $0.contains(start) } } ?? holders
            guard !near.isEmpty else { return false }
            let trace = StrokeTrace(stroke)
            return near.contains { $0.contains(trace) }
        }
        let items = shapes.filter { shape in
            !selection.items.contains(shape.id) && holders.contains { $0.contains(ShapeTrace(shape)) }
        }
        return PageSelection(
            strokes: selection.strokes.union(strokes.map(\.id)),
            items: selection.items.union(items.map(\.id))
        )
    }

    /// The box around everything in a selection.
    public func bounds(of selection: PageSelection) -> PageRect? {
        let boxes = boxes(of: selection)
        return boxes.dropFirst().reduce(boxes.first) { $0?.union($1) }
    }

    /// The boxes around everything in a selection, one by one.
    public func boxes(of selection: PageSelection) -> [PageRect] {
        let strokes = editableLayers.flatMap(\.strokes).filter { selection.strokes.contains($0.id) }
        let shapes = editableShapes.filter { selection.items.contains($0.id) }
        return strokes.compactMap { StrokeTrace($0).bounds } + shapes.map(\.drawnBounds)
    }

    /// Puts others in the place of the selected strokes and shapes, or nothing where the list is empty. There are no changes
    /// if everything stays the same.
    public func changes(
        of selection: PageSelection,
        strokes: (Stroke) -> [Stroke],
        shapes: (PageShape) -> [PageShape]
    ) -> [ContentChange] {
        let ink = editableLayers.compactMap { layer in
            let selected = layer.strokes.filter { selection.strokes.contains($0.id) }
            let new: [StrokeID: [Stroke]] = selected.reduce(into: [:]) { changed, stroke in
                let strokes = strokes(stroke)
                if strokes != [stroke] { changed[stroke.id] = strokes }
            }
            return InkChange.replacing(new, in: layer)
        }
        let selected = editableShapes.filter { selection.items.contains($0.id) }
        let new: [ItemID: [JSONValue]] = selected.reduce(into: [:]) { changed, shape in
            let shapes = shapes(shape)
            if shapes != [shape] { changed[shape.id] = shapes.map { JSONValue.object($0.fields) } }
        }
        // Items come last, because layers of ink are found by their place among them.
        return ink.map(ContentChange.ink)
            + [ItemChange.replacing(new, on: self)].compactMap(\.self).map(ContentChange.items)
    }
}

extension Stroke {
    /// Where the stroke begins. `nil` if a part was erased, because that place may no longer be visible.
    fileprivate var visibleStart: PagePoint? {
        mask == nil ? points.first.map { transform.applied(to: PagePoint(x: $0.x, y: $0.y)) } : nil
    }
}

extension PageRect {
    fileprivate var area: Double { width * height }
}
