public import NotebookFormat
public import NotebookGeometry

extension LoadedPage {
    /// The shapes and connectors that can be changed, from bottom to top.
    public var editableItems: [PageItem] {
        let held = itemsHeldByGroups(in: contents.items)
        return contents.items.filter { item in
            switch item {
            case .shape(let shape): !shape.isLocked && !held.contains(shape.id)
            case .connector(let connector): !connector.isLocked
            case .ink, .group, .other: false
            }
        }
    }

    public var editableShapes: [PageShape] {
        editableItems.compactMap(\.shape)
    }

    /// Connectors in a group can't follow yet, so the shapes that they are attached to stay where they are.
    private func itemsHeldByGroups(in items: [PageItem]) -> Set<ItemID> {
        items.reduce(into: []) { ids, item in
            guard case .group(let group) = item else { return }
            ids.formUnion(group.items.compactMap(\.connector).flatMap(\.items))
            ids.formUnion(itemsHeldByGroups(in: group.items))
        }
    }

    /// Every shape that a connector can be attached to.
    public var shapes: [ItemID: PageShape] {
        contents.items.compactMap(\.shape).reduce(into: [:]) { $0[$1.id] = $1 }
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

    /// The connectors that follow when these shapes change, with their new lines.
    public func followers(of changed: [PageShape], besides selection: PageSelection) -> [PageConnector] {
        let ids = Set(changed.map(\.id))
        let all = changed.reduce(into: shapes) { $0[$1.id] = $1 }
        return contents.items.compactMap(\.connector)
            .filter { !selection.items.contains($0.id) && !$0.items.isDisjoint(with: ids) }
            .map { $0.routed(among: all) }
    }

    /// Makes the connectors fit to changed items. They follow shapes, let go of deleted ones, and copies are attached to
    /// copies.
    func connecting(_ changed: [ItemID: [PageItem]]) -> [ItemID: [PageItem]] {
        var places = shapes
        var copies: [ItemID: ItemID] = [:]
        var moved: Set<ItemID> = []
        for (id, items) in changed {
            let new = items.first { $0.id == id }?.shape
            if new?.frame != places[id]?.frame || new?.rotation != places[id]?.rotation { moved.insert(id) }
            places[id] = new
            for item in items where item.id != id {
                copies[id] = item.id
                places[item.id] = item.shape
            }
        }
        var result = changed
        for connector in contents.items.compactMap(\.connector) {
            let versions = changed[connector.id]?.compactMap(\.connector)
            guard versions != nil || !connector.items.isDisjoint(with: moved) else { continue }
            result[connector.id] = (versions ?? [connector]).map { version in
                var new = version.id == connector.id ? version : version.copy(as: version.id, renaming: copies)
                let gone = new.items.filter { changed[$0]?.isEmpty == true }
                if !gone.isEmpty { new = new.released(from: gone.contains) }
                // The line of a deleted shape stays as it was.
                let isRight =
                    versions == nil && new.items.isDisjoint(with: moved)
                    || (versions != nil || new.route != .orthogonal) && new.fits(places, before: connector)
                return .connector(isRight ? new : new.routed(among: places))
            }
        }
        return result
    }
}

extension PageConnector {
    /// Between the end of a line and its place. Nobody can see less, and software rounds in different ways.
    private static let tolerance = 0.25

    /// What both ends are attached to.
    var items: Set<ItemID> { Set([from.item, to.item].compactMap(\.self)) }

    /// Whether the line is still right. Other software can have drawn it in its own way, so it isn't changed without need.
    ///
    /// A way with right angles can be wrong although its ends are right, because it goes around the shapes.
    fileprivate func fits(_ shapes: [ItemID: PageShape], before: PageConnector) -> Bool {
        guard route == before.route else { return false }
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
    public var shape: PageShape? {
        if case .shape(let shape) = self { shape } else { nil }
    }

    public var connector: PageConnector? {
        if case .connector(let connector) = self { connector } else { nil }
    }

    /// What a tool touches. `nil` for items that this version doesn't change.
    public var trace: ItemTrace? {
        switch self {
        case .shape(let shape): ItemTrace(shape)
        case .connector(let connector): ItemTrace(connector)
        case .ink, .group, .other: nil
        }
    }

    var fields: JSONValue? {
        switch self {
        case .shape(let shape): .object(shape.fields)
        case .connector(let connector): .object(connector.fields)
        case .ink, .group, .other: nil
        }
    }

    /// The same item at another place. Connectors let go of shapes that don't move along.
    public func moved(by transform: PageTransform, with others: Set<ItemID>) -> PageItem {
        switch self {
        case .shape(let shape): .shape(shape.moved(by: transform))
        case .connector(let connector): .connector(connector.moved(by: transform, follows: others.contains))
        case .ink, .group, .other: self
        }
    }

    /// Under another id. Connectors are attached to items under their new names.
    public func copy(as id: ItemID, renaming names: [ItemID: ItemID] = [:]) -> PageItem {
        switch self {
        case .shape(let shape): .shape(shape.copy(as: id))
        case .connector(let connector): .connector(connector.copy(as: id, renaming: names))
        case .ink, .group, .other: self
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
        case .ink, .group, .other: return self
        }
    }
}
