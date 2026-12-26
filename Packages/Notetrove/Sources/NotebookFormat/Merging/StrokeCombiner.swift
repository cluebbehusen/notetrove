/// Combines two versions of a page to which both sides only added strokes. See section 10, rule 2.
struct StrokeCombiner {
    private typealias Strokes = [StrokeID: JSONObject]

    private var onlyFirst: [Strokes.Element] = []
    private var onlySecond: [Strokes.Element] = []

    /// The first page with the strokes of both, or `nil` if they can't be combined safely.
    static func combine(_ first: Page, _ second: Page) -> Page? {
        var combiner = StrokeCombiner()
        return combiner.combine(first, second)
    }

    private mutating func combine(_ first: Page, _ second: Page) -> Page? {
        let ignored: Set = ["id", "conflictOf", "clock", "merged", "items", "erased"]
        guard first.fields.removing(ignored) == second.fields.removing(ignored),
            first.items.count == second.items.count, first.hasValidErasedStrokes, second.hasValidErasedStrokes
        else { return nil }

        var items: [JSONValue] = []
        for (one, two) in zip(first.items, second.items) {
            guard let item = one == two ? one : combineLayers(one, two) else { return nil }
            items.append(item)
        }

        var page = first
        page.items = items
        let present = page.strokeIDs
        let added = Set((onlyFirst + onlySecond).map(\.key))
        let erased = first.erasedStrokes.union(second.erasedStrokes)
        guard present.count(where: added.contains) == added.count, erased.isDisjoint(with: added), areApart() else {
            return nil
        }
        page.erasedStrokes = erased.subtracting(present)
        return page
    }

    private mutating func combineLayers(_ first: JSONValue, _ second: JSONValue) -> JSONValue? {
        guard var layer = first.object, let other = second.object, layer["type"] == .string("ink"),
            layer.removing(["strokes"]) == other.removing(["strokes"]),
            let (order, ours) = Self.strokes(of: layer), let (otherOrder, theirs) = Self.strokes(of: other),
            ours.allSatisfy({ theirs[$0.key] == nil || theirs[$0.key] == $0.value })
        else { return nil }

        onlyFirst += ours.filter { theirs[$0.key] == nil }
        onlySecond += theirs.filter { ours[$0.key] == nil }
        let all = ours.merging(theirs) { stroke, _ in stroke }
        layer["strokes"] = JSONValue(order.woven(with: otherOrder).compactMap { all[$0].map(JSONValue.object) })
        return .object(layer)
    }

    /// `nil` if a stroke has no valid id, or if two have the same one. Combining could then lose a stroke.
    private static func strokes(of layer: JSONObject) -> (order: [StrokeID], strokes: Strokes)? {
        guard let entries = layer["strokes"]?.elements else { return nil }
        var order: [StrokeID] = []
        var strokes: Strokes = [:]
        for entry in entries {
            guard let stroke = entry.object, let id = stroke["id"]?.string.flatMap(StrokeID.init),
                strokes.updateValue(stroke, forKey: id) == nil
            else { return nil }
            order.append(id)
        }
        return (order, strokes)
    }

    private func areApart() -> Bool {
        let first = onlyFirst.map { StrokeBounds($0.value) }
        let second = onlySecond.map { StrokeBounds($0.value) }
        return first.allSatisfy { one in
            second.allSatisfy { two in
                guard let one, let two else { return false }
                return one.isApart(from: two)
            }
        }
    }
}
