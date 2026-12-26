public import NotebookFormat

/// Something a person has done to a notebook, and can undo.
public enum NotebookChange: Hashable, Sendable {
    /// Changes in several layers of a page that belong together.
    case ink(PageID, [InkChange])
    case insertPage(Page, index: Int)
    case deletePage(PageID)
    case movePage(PageID, index: Int)

    /// The page whose contents the change depends on.
    var page: PageID {
        switch self {
        case .ink(let page, _), .deletePage(let page), .movePage(let page, _): page
        case .insertPage(let page, _): page.id
        }
    }
}

/// Changes that can be undone or made again.
struct ChangeHistory {
    private static let longest = 500

    /// The changes that undo what was done, the latest last.
    private(set) var undoSteps: [NotebookChange] = []
    /// The changes that do again what was undone, the latest last.
    private(set) var redoSteps: [NotebookChange] = []

    mutating func record(inverse: NotebookChange) {
        undoSteps.append(inverse)
        undoSteps.removeFirst(max(undoSteps.count - Self.longest, 0))
        redoSteps = []
    }

    /// Takes back the latest step. `apply` makes a change and returns its inverse, or `nil` if it isn't possible anymore.
    mutating func undo(_ apply: (NotebookChange) -> NotebookChange?) -> Bool {
        guard let inverse = undoSteps.popLast().flatMap(apply) else { return false }
        redoSteps.append(inverse)
        return true
    }

    mutating func redo(_ apply: (NotebookChange) -> NotebookChange?) -> Bool {
        guard let inverse = redoSteps.popLast().flatMap(apply) else { return false }
        undoSteps.append(inverse)
        return true
    }

    /// Forgets the steps of a page that was replaced, because they don't describe it anymore.
    mutating func forget(_ page: PageID) {
        undoSteps.removeAll { $0.page == page }
        redoSteps.removeAll { $0.page == page }
    }
}
