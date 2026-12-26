import NotebookFormat

/// What has changed in memory since the last save.
struct UnsavedChanges {
    /// In the order of their first change.
    private(set) var pages: [PageID] = []
    var includesPageList = false
    /// Pages that something was removed from. It may have moved to another page.
    private var reducedPages: Set<PageID> = []

    var isEmpty: Bool {
        pages.isEmpty && !includesPageList
    }

    /// Pages that lost something come last, so that it is never missing on both pages if the app is stopped.
    var savingOrder: [PageID] {
        pages.filter { !reducedPages.contains($0) } + pages.filter(reducedPages.contains)
    }

    mutating func add(_ page: PageID, isReduced: Bool) {
        if !pages.contains(page) {
            pages.append(page)
        }
        if isReduced {
            reducedPages.insert(page)
        }
    }

    mutating func remove(_ page: PageID) {
        pages.removeAll { $0 == page }
        reducedPages.remove(page)
    }
}
