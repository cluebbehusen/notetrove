import NotebookFormat

/// What has changed in memory since the last save.
struct UnsavedChanges {
    /// In the order of their first change.
    private(set) var pages: [PageID] = []
    var includesPageList = false
    /// For pages that strokes have moved away from, where they are now.
    private var destinations: [PageID: Set<PageID>] = [:]

    var isEmpty: Bool {
        pages.isEmpty && !includesPageList
    }

    /// A page that something has moved away from comes after its destination, so that it is never missing on both pages
    /// if the app is stopped. Pages that have exchanged something are saved in any order, and a move is saved at once so
    /// that this hardly ever happens.
    var savingOrder: [PageID] {
        var order: [PageID] = []
        var waiting = pages
        while let first = waiting.first {
            let next = waiting.first { destinations[$0, default: []].isDisjoint(with: waiting) } ?? first
            order.append(next)
            waiting.removeAll { $0 == next }
        }
        return order
    }

    mutating func add(_ page: PageID) {
        if !pages.contains(page) {
            pages.append(page)
        }
    }

    mutating func add(_ changes: [PageID: [InkChange]]) {
        let targets = Set(changes.filter { $0.value.contains { !$0.inserted.isEmpty } }.keys)
        for (page, changes) in changes {
            add(page)
            if changes.contains(where: { !$0.removed.isEmpty }) {
                destinations[page, default: []].formUnion(targets.subtracting([page]))
            }
        }
    }

    mutating func remove(_ page: PageID) {
        pages.removeAll { $0 == page }
        destinations[page] = nil
    }
}
