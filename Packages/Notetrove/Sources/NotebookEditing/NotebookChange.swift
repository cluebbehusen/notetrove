public import NotebookFormat

/// Something a person has done to a notebook, and can undo.
public enum NotebookChange: Hashable, Sendable {
    /// Changes in several layers that belong together. More than one page changes when something moves between them.
    case ink([PageID: [InkChange]])
    case insertPage(Page, index: Int)
    case deletePage(PageID)
    case movePage(PageID, index: Int)
    case paper(isAlwaysLight: Bool)
    /// `nil` stands for the first page.
    case cover(String?)

    /// Whether it depends on the order of the pages.
    var changesPageList: Bool {
        switch self {
        case .insertPage, .deletePage, .movePage: true
        case .ink, .paper, .cover: false
        }
    }

    public static func ink(_ page: PageID, _ changes: [InkChange]) -> NotebookChange {
        .ink([page: changes])
    }

    /// The pages that the change is about.
    var pages: Set<PageID> {
        switch self {
        case .ink(let changes): Set(changes.keys)
        case .deletePage(let page), .movePage(let page, _): [page]
        case .insertPage(let page, _): [page.id]
        case .paper, .cover: []
        }
    }

    /// The page on which the change can be seen best: the one that gets the most strokes. `nil` for the settings of the
    /// notebook.
    var mainPage: PageID? {
        guard case .ink(let changes) = self else { return pages.first }
        let counts = changes.mapValues { $0.reduce(0) { $0 + $1.inserted.count } }
        return counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }
}

/// Changes that can be undone or made again.
struct ChangeHistory {
    private static let longest = 500

    /// The changes that undo what was done, the latest last.
    private(set) var undoSteps: [NotebookChange] = []
    /// The changes that do again what was undone, the latest last.
    private(set) var redoSteps: [NotebookChange] = []
    /// Whether the last step is the latest change. After an undo, it belongs to something else.
    private var canExtendLast = false

    mutating func record(inverse: NotebookChange) {
        undoSteps.append(inverse)
        undoSteps.removeFirst(max(undoSteps.count - Self.longest, 0))
        redoSteps = []
        canExtendLast = true
    }

    /// Makes a change part of the step before it, if both are ink on the same pages.
    mutating func extendLast(with inverse: NotebookChange) {
        guard canExtendLast, case .ink(let changes) = inverse, case .ink(let earlier)? = undoSteps.last,
            changes.keys == earlier.keys
        else {
            record(inverse: inverse)
            return
        }
        undoSteps[undoSteps.count - 1] = .ink(changes.merging(earlier) { $0 + $1 })
        redoSteps = []
    }

    /// Takes back the latest step. `apply` makes a change and returns its inverse, or `nil` if it isn't possible anymore.
    mutating func undo(_ apply: (NotebookChange) -> NotebookChange?) -> Bool {
        canExtendLast = false
        guard let inverse = undoSteps.popLast().flatMap(apply) else { return false }
        redoSteps.append(inverse)
        return true
    }

    mutating func redo(_ apply: (NotebookChange) -> NotebookChange?) -> Bool {
        canExtendLast = false
        guard let inverse = redoSteps.popLast().flatMap(apply) else { return false }
        undoSteps.append(inverse)
        return true
    }

    /// Forgets the steps of a page that was replaced, because they don't describe it anymore.
    mutating func forget(_ page: PageID) {
        canExtendLast = false
        undoSteps.removeAll { $0.pages.contains(page) }
        redoSteps.removeAll { $0.pages.contains(page) }
    }

    /// Forgets the steps with places in a list that was changed by someone else.
    mutating func forgetPageList() {
        canExtendLast = false
        undoSteps.removeAll(where: \.changesPageList)
        redoSteps.removeAll(where: \.changesPageList)
    }
}
