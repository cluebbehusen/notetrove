/// A page list together with the pages that could be read.
public struct Notebook: Hashable, Sendable {
    public var pageList: PageList
    public var pages: [PageID: Page]

    public init(pageList: PageList, pages: [PageID: Page]) {
        self.pageList = pageList
        self.pages = pages
    }
}

/// Something in the result of a merge that a person may want to know.
public enum MergeNote: Hashable, Sendable {
    /// Both devices had written on the page in different places. It now contains all of it.
    case combined(PageID)
    /// Both devices had changed the page in ways that can't be combined, so there are now two.
    case keptBoth(PageID, copy: PageID)
    /// One device had deleted the page, and the other had changed it.
    case editedAfterDeletion(PageID)
    /// The page is a conflict copy that hasn't arrived, and was made again from the version that lost. The device that
    /// edits it needs a new id, because it may have edited the original copy before.
    case madeAgain(PageID)
    /// The page is listed, but neither side has it.
    case missing(PageID)
}

public struct DifferentNotebooksError: Error {}

extension Notebook {
    /// Merges two versions of the same notebook. The order of the two makes no difference.
    ///
    /// Pages that are the same in both don't have to be loaded. If their headers are given as `unchanged`, the result
    /// lists them but doesn't contain them. An unchanged page that isn't listed there has been deleted. Pages that exist
    /// but haven't been looked at can be named in `notLoaded`, so that they aren't taken for missing.
    public func merged(
        with other: Notebook,
        unchanged: [PageHeader] = [],
        notLoaded: Set<PageID> = []
    ) throws(DifferentNotebooksError) -> (Notebook, notes: [MergeNote]) {
        try merged(with: other, unchanged: unchanged, notLoaded: notLoaded, rules: MergeRules.current)
    }

    func merged(
        with other: Notebook,
        unchanged: [PageHeader] = [],
        notLoaded: Set<PageID> = [],
        rules: Int
    ) throws(DifferentNotebooksError) -> (Notebook, notes: [MergeNote]) {
        guard pageList.id == other.pageList.id else { throw DifferentNotebooksError() }
        var merge = PageMerge(pages, rules: rules)
        merge.add(Array(other.pages.values))
        let deletions = Deletions(pageList, other.pageList)
        merge.remove(deletions)
        let recovered = merge.pages.keys.filter { id in
            deletions.marks[id] != nil && (pages[id] == nil || other.pages[id] == nil)
        }

        let unchanged = unchanged.filter { !deletions.apply(to: $0) }
        let available = Set(merge.pages.keys).union(unchanged.map(\.id))
        let listed = Set(pageList.pages).union(other.pageList.pages)
        let absent = listed.subtracting(available).filter { !deletions.apply(toMissing: $0) }
        let versions = Array(pages.values) + Array(other.pages.values)
        merge.restoreCopies(of: versions, missing: absent.subtracting(notLoaded).filter { deletions.marks[$0] == nil })
        let missing = absent.subtracting(merge.pages.keys)
        let list = pageList.merged(
            with: other.pageList,
            pages: merge.pages.values.map(PageHeader.init) + unchanged,
            missing: missing,
            deletions: deletions,
            rules: rules
        )
        let notes =
            merge.notes + recovered.sorted().map(MergeNote.editedAfterDeletion)
            + list.pages.filter(missing.subtracting(notLoaded).contains).map(MergeNote.missing)
        return (Notebook(pageList: list, pages: merge.pages), notes)
    }
}
