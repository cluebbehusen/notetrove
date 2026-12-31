public import NotebookFormat
public import NotebookGeometry

extension LoadedPage {
    /// The shapes, connectors, and groups that a tap selects, from bottom to top.
    public var selectableItems: [PageItem] {
        contents.items.filter { item in
            switch item {
            case .shape, .connector: true
            case .group: item.nested.allSatisfy(\.isKnown)
            case .ink, .other: false
            }
        }
    }

    /// The ones that aren't locked.
    public var editableItems: [PageItem] {
        selectableItems.filter { !$0.isLocked }
    }

    public var editableShapes: [PageShape] {
        editableItems.compactMap(\.shape)
    }

    /// Every shape that a connector can be attached to, also in groups.
    public var shapes: [ItemID: PageShape] {
        contents.items.flatMap(\.nested).compactMap(\.shape).reduce(into: [:]) { $0[$1.id] = $1 }
    }

    /// The selected items, and what is in selected groups.
    public func nestedIDs(of selection: PageSelection) -> Set<ItemID> {
        Set(contents.items.filter { selection.items.contains($0.id) }.flatMap(\.nested).map(\.id))
    }

    /// Where the end of a line that comes from `other` attaches, `nil` if no shape is near. Inside of several shapes, it
    /// is the smallest one.
    public func attachment(
        near point: PagePoint,
        from other: PagePoint,
        reach: Double
    ) -> (shape: PageShape, point: AttachmentPoint)? {
        shapes.values.compactMap { shape in
            shape.attachment(near: point, from: other, reach: reach).map { (shape, $0) }
        }
        .min { first, second in
            // The outline next to the pen is meant, also if a smaller shape is near.
            (first.1.distance ?? reach, first.0.frame.area, first.0.id)
                < (second.1.distance ?? reach, second.0.frame.area, second.0.id)
        }
    }

    /// Everything with a line to these items, as it looks when they have changed.
    public func followers(of changed: [PageItem]) -> [PageItem] {
        let ids = Set(changed.flatMap(\.nested).map(\.id))
        let new = connecting(changed.reduce(into: [:]) { $0[$1.id] = [$1] })
        return contents.items.filter { item in
            !ids.contains(item.id)
                && item.nested.contains { $0.connector.map { !$0.items.isDisjoint(with: ids) } ?? false }
        }
        .flatMap { new[$0.id] ?? [$0] }
    }

    /// Makes the connectors fit to changed items. They follow shapes, let go of deleted ones, and copies are attached to
    /// copies.
    func connecting(_ changed: [ItemID: [PageItem]]) -> [ItemID: [PageItem]] {
        let change = DiagramChange(of: contents.items, to: changed)
        return contents.items.reduce(into: changed) { result, item in
            let new = (changed[item.id] ?? [item]).map { change.connected($0, isCopy: $0.id != item.id) }
            if changed[item.id] != nil || new != [item] { result[item.id] = new }
        }
    }
}

/// Where the shapes of a page are before and after a change.
private struct DiagramChange {
    private let before: [ItemID: PageItem]
    private let after: [ItemID: PageShape]
    private let copies: [ItemID: ItemID]
    private let moved: Set<ItemID>
    private let gone: Set<ItemID>

    init(of items: [PageItem], to changed: [ItemID: [PageItem]]) {
        let old = items.flatMap(\.nested).reduce(into: [:]) { $0[$1.id] = $1 }
        var after = old.compactMapValues(\.shape)
        var copies: [ItemID: ItemID] = [:]
        for (id, versions) in changed {
            let nested = old[id]?.nested ?? []
            for item in nested { after[item.id] = nil }
            for shape in versions.flatMap(\.nested).compactMap(\.shape) { after[shape.id] = shape }
            for copy in versions where copy.id != id {
                for (original, copy) in zip(nested, copy.nested) { copies[original.id] = copy.id }
            }
        }
        before = old
        self.after = after
        self.copies = copies
        let shapes = old.compactMapValues(\.shape)
        gone = Set(shapes.keys.filter { after[$0] == nil })
        moved = Set(
            shapes.filter { id, shape in
                after[id]?.frame != shape.frame || after[id]?.rotation != shape.rotation
            }
            .keys
        )
    }

    func connected(_ item: PageItem, isCopy: Bool) -> PageItem {
        switch item {
        case .connector(let connector): .connector(connected(connector, isCopy: isCopy))
        case .group(let group): .group(group.map { connected($0, isCopy: isCopy) })
        case .ink, .shape, .other: item
        }
    }

    private func connected(_ connector: PageConnector, isCopy: Bool) -> PageConnector {
        var new = isCopy ? connector.copy(as: connector.id, renaming: copies) : connector
        let old = before[connector.id]?.connector
        if !new.items.isDisjoint(with: gone) { new = new.released(from: gone.contains) }
        if connector == old {
            // The line of a deleted shape stays as it was.
            if new.items.isDisjoint(with: moved) { return new }
            // A way with right angles goes around the shapes. It can be wrong although its ends are right.
            if new.route == .orthogonal { return new.routed(among: after) }
        }
        return new.fits(after, route: old?.route ?? new.route) ? new : new.routed(among: after)
    }
}

extension PageConnector {
    /// Between the end of a line and its place. Nobody can see less, and software rounds in different ways.
    private static let tolerance = 0.25

    /// What both ends are attached to.
    var items: Set<ItemID> { Set([from.item, to.item].compactMap(\.self)) }

    /// Whether the line is still right. Other software can have drawn it in its own way, so it isn't changed without need.
    fileprivate func fits(_ shapes: [ItemID: PageShape], route old: Route) -> Bool {
        guard route == old else { return false }
        let points = path.points
        return zip([from, to], [points[0], points[points.count - 1]]).allSatisfy { end, point in
            switch end {
            case .free(let place): place.distance(to: point) < Self.tolerance
            case .attached(let item, let position):
                shapes[item].map { $0.attachment(at: position).point.distance(to: point) < Self.tolerance } ?? true
            }
        }
    }
}

extension PageItem {
    /// Whether this version can change it.
    fileprivate var isKnown: Bool {
        if case .other = self { false } else { true }
    }

    /// A group with something locked in it can't be changed either.
    public var isLocked: Bool {
        switch self {
        case .shape(let shape): shape.isLocked
        case .connector(let connector): connector.isLocked
        case .group(let group): group.isLocked || group.items.contains(where: \.isLocked)
        case .ink(let layer): layer.isLocked
        case .other: true
        }
    }

    func locked(_ isLocked: Bool) -> PageItem {
        switch self {
        case .shape(var shape):
            shape.isLocked = isLocked
            return .shape(shape)
        case .connector(var connector):
            connector.isLocked = isLocked
            return .connector(connector)
        case .group(var group):
            if !isLocked { group = group.map { $0.locked(false) } }
            group.isLocked = isLocked
            return .group(group)
        case .ink(let layer): return .ink(layer.locked(isLocked))
        case .other: return self
        }
    }

    var json: JSONValue? {
        fields.map(JSONValue.object)
    }

    /// The same item at another place. Connectors let go of shapes that don't move along.
    public func moved(by transform: PageTransform, with others: Set<ItemID>) -> PageItem {
        switch self {
        case .shape(let shape): .shape(shape.moved(by: transform))
        case .connector(let connector): .connector(connector.moved(by: transform, follows: others.contains))
        case .group(let group):
            .group(
                group.map { [others = others.union(group.items.flatMap(\.nested).map(\.id))] item in
                    item.moved(by: transform, with: others)
                }
            )
        case .ink(let layer): .ink(layer.copy(as: layer.id, strokes: layer.strokes.map { $0.moved(by: transform) }))
        case .other: self
        }
    }

    /// Under another id. Connectors are attached to items under their new names. `newID` gives the strokes in a group ids
    /// that are free on the page.
    public func copy(
        as id: ItemID,
        renaming names: [ItemID: ItemID] = [:],
        newID: () -> StrokeID
    ) -> PageItem {
        switch self {
        case .shape(let shape): .shape(shape.copy(as: id))
        case .connector(let connector): .connector(connector.copy(as: id, renaming: names))
        case .group(let group):
            .group(group.copy(as: id).renamed(names, newID))
        case .ink(let layer): .ink(layer.copy(as: id, strokes: layer.strokes.map { $0.copy(as: newID()) }))
        case .other: self
        }
    }

    /// With other lines. In a group, all shapes and connectors change, and the ink stays as it is.
    public func lined(_ change: (inout LineStyle) -> Void) -> PageItem {
        switch self {
        case .shape(var shape):
            var stroke = shape.stroke ?? LineStyle(color: .black, width: 0)
            change(&stroke)
            if shape.stroke != nil || stroke.width > 0 { shape.stroke = stroke }
            return .shape(shape)
        case .connector(var connector):
            change(&connector.stroke)
            return .connector(connector)
        case .group(let group): return .group(group.map { $0.lined(change) })
        case .ink, .other: return self
        }
    }

    /// `nil` empties shapes.
    public func filled(_ color: PageColor?) -> PageItem {
        switch self {
        case .shape(var shape):
            shape.fill = color
            return .shape(shape)
        case .group(let group): return .group(group.map { $0.filled(color) })
        case .connector, .ink, .other: return self
        }
    }

    public func colored(_ color: PageColor) -> PageItem {
        switch self {
        case .shape(var shape):
            shape.stroke?.color = color
            return .shape(shape)
        case .connector(var connector):
            connector.stroke.color = color
            return .connector(connector)
        case .group(let group): return .group(group.map { $0.colored(color) })
        case .ink(let layer):
            return .ink(layer.copy(as: layer.id, strokes: layer.strokes.map { $0.colored(color) }))
        case .other: return self
        }
    }
}

extension PageGroup {
    /// Every member gets a new id, or the one that it has in `names`.
    fileprivate func renamed(_ names: [ItemID: ItemID], _ newID: () -> StrokeID) -> PageGroup {
        let names = items.flatMap(\.nested).reduce(into: names) { names, item in
            if names[item.id] == nil { names[item.id] = ItemID() }
        }
        return map { $0.copy(as: names[$0.id, default: $0.id], renaming: names, newID: newID) }
    }
}

extension Stroke {
    public func colored(_ color: PageColor) -> Stroke {
        var stroke = self
        stroke.color = color
        return stroke
    }
}
