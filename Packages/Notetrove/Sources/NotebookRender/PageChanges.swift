public import NotebookFormat

extension PageContents {
    /// The strokes that differ from an earlier state of the page, or `nil` if anything else differs too.
    ///
    /// Drawing the places of a few strokes again is much quicker than drawing the whole page. It isn't enough if ink in
    /// a group has changed, or an item that isn't ink.
    public func changedStrokes(since old: PageContents) -> Set<StrokeID>? {
        guard old.withoutStrokes == withoutStrokes else { return nil }
        var changed: Set<StrokeID> = []
        for (before, after) in zip(old.layers, layers) {
            for change in after.strokes.difference(from: before.strokes) {
                switch change {
                case .insert(_, let stroke, _), .remove(_, let stroke, _): changed.insert(stroke.id)
                }
            }
        }
        return changed
    }

    /// The layers that aren't in a group.
    private var layers: [InkLayer] {
        items.compactMap { if case .ink(let layer) = $0 { layer } else { nil } }
    }

    private var withoutStrokes: PageContents {
        layers.reduce(self) { $0.replacingStrokes(of: $1, with: []) }
    }
}
