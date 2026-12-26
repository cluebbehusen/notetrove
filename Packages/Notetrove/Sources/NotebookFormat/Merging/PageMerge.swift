/// Collects versions of pages, and settles the conflicts between versions of the same page.
struct PageMerge {
    let rules: Int
    private(set) var pages: [PageID: Page]
    private(set) var notes: [MergeNote] = []

    init(_ pages: [PageID: Page] = [:], rules: Int = MergeRules.current) {
        self.pages = pages
        self.rules = rules
    }

    /// Adds versions of pages, and then the copies that this makes.
    ///
    /// A copy can already exist in several versions. Those have to be settled first, or the result would depend on the
    /// order.
    mutating func add(_ versions: [Page]) {
        var waiting = versions
        while !waiting.isEmpty {
            waiting = waiting.sorted { $0.id < $1.id }.compactMap { add($0) }
        }
    }

    /// Removes the pages that were deleted after their last edit.
    mutating func remove(_ deletions: Deletions) {
        pages = pages.filter { !deletions.apply(to: PageHeader($0.value)) }
    }

    /// Makes missing conflict copies again if the version that lost is at hand.
    ///
    /// A sync service can deliver the winning page and the page list long before the copy. Until then the writing in the
    /// copy would be nowhere to be seen.
    mutating func restoreCopies(of versions: [Page], missing: Set<PageID>) {
        guard !missing.isEmpty else { return }
        let copies = versions.map(\.conflictCopy).filter { missing.contains($0.id) }
        add(copies)
        notes += Set(copies.map(\.id)).sorted().map(MergeNote.madeAgain)
    }

    /// Returns a copy to add as well if both versions have to stay.
    private mutating func add(_ page: Page) -> Page? {
        guard let other = pages[page.id] else {
            pages[page.id] = page
            return nil
        }
        guard page != other else { return nil }
        let hash = ContentHash.of(page)
        let otherHash = ContentHash.of(other)
        if hash == otherHash {
            pages[page.id] = page.joined(withSameContents: other)
            return nil
        }
        if let kept = MergeRules.newer(of: page, other) {
            pages[page.id] = kept
            return nil
        }
        return hash > otherHash ? settle(winner: page, loser: other) : settle(winner: other, loser: page)
    }

    private mutating func settle(winner: Page, loser: Page) -> Page? {
        let (rules, mark) = MergeRules.settling(winner, loser, own: rules)
        let combined = rules >= 1 ? StrokeCombiner.combine(winner, loser) : nil
        var page = combined ?? winner
        page.clock = winner.clock.merged(with: loser.clock)
        page.mergeRules = mark
        pages[page.id] = page
        guard combined == nil else {
            notes.append(.combined(page.id))
            return nil
        }
        let copy = loser.conflictCopy
        notes.append(.keptBoth(page.id, copy: copy.id))
        return copy
    }
}

extension Page {
    /// The page that is added when this version loses a conflict. Every device makes the same one.
    fileprivate var conflictCopy: Page {
        let copyID = ContentHash.idOfCopy(of: id, contents: ContentHash.of(self))
        return copy(as: copyID, clock: clock.renamingDevices { ContentHash.deviceInCopy(copyID, $0) })
    }

    /// The two can still differ in which page they are a copy of.
    fileprivate func joined(withSameContents other: Page) -> Page {
        let isFirst =
            switch clock.compared(to: other.clock) {
            case .newer: true
            case .older: false
            case .same, .conflicting: originalText > other.originalText
            }
        var joined = isFirst ? self : other
        joined.clock = clock.merged(with: other.clock)
        joined.mergeRules = max(mergeRules, other.mergeRules)
        return joined
    }

    private var originalText: String {
        conflictOf?.description ?? ""
    }
}
