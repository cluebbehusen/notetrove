public import NotebookFormat
import NotebookGeometry

extension LoadedPage {
    /// Gives shapes a fill, or empties them. One that had none goes below what is inside of it, because the fill would
    /// cover that.
    public func filling(_ selection: PageSelection, with color: PageColor?) -> [ContentChange] {
        let selected = contents.items.indices.filter { index in
            let item = contents.items[index]
            return selection.items.contains(item.id) && !item.isLocked && item.filled(color) != item
        }
        guard !selected.isEmpty else { return [] }
        let order = color == nil ? Array(contents.items.indices) : contents.items.order(filling: selected)
        let inserted = order.enumerated().filter { selected.contains($0.element) }.compactMap { place, index in
            contents.items[index].filled(color).json.map { Placed(index: place, element: $0) }
        }
        let removed = selected.map { Placed(index: $0, element: page.items[$0]) }
        return [.items(ItemChange(removed: removed, inserted: inserted))]
    }
}

extension PageItem {
    /// `nil` empties shapes. In a group, all of them change.
    func filled(_ color: PageColor?) -> PageItem {
        switch self {
        case .shape(var shape):
            shape.fill = color
            return .shape(shape)
        case .group(let group):
            let order = Array(group.items.indices)
            return .group(
                group.ordered(color == nil ? order : group.items.order(filling: order)).map { $0.filled(color) }
            )
        case .connector, .ink, .other: return self
        }
    }

    fileprivate var hasEmptyShape: Bool { nested.compactMap(\.shape).contains { $0.fill == nil } }
}

extension [PageItem] {
    /// The items from bottom to top after some of them have got a fill, by the places they had before.
    fileprivate func order(filling selected: [Int]) -> [Int] {
        var order = Array<Int>(indices)
        for index in selected where self[index].hasEmptyShape {
            let inside = inside(self[index])
            let place = order.firstIndex(of: index) ?? 0
            if let lowest = order[..<place].firstIndex(where: { inside.contains(self[$0].id) }) {
                order.insert(order.remove(at: place), at: lowest)
            }
        }
        return order
    }

    /// Everything that a fill would cover completely, locked or not, and the lines that lead there.
    private func inside(_ holder: PageItem) -> Set<ItemID> {
        let trace = ItemTrace(holder)
        let inside = filter { $0.id != holder.id && $0.bounds != nil && trace.contains(ItemTrace($0)) }
        let ids = Set(inside.map(\.id))
        let lines = compactMap(\.connector).filter { !$0.items.isDisjoint(with: ids) }
        return ids.union(lines.map(\.id))
    }
}
