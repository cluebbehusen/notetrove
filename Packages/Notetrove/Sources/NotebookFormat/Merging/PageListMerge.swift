extension PageList {
    /// Merges two versions of a page list. `pages` are the pages that exist after merging, and `missing` those that
    /// should exist but aren't on this device.
    func merged(with other: PageList, pages: [PageHeader], missing: Set<PageID>, deletions: Deletions, rules: Int)
        -> PageList
    {
        let hash = ContentHash.of(self)
        let otherHash = ContentHash.of(other)
        let newer = MergeRules.newer(of: self, other)
        let isFirst = newer.map { $0 == self } ?? (hash >= otherHash)
        let (winner, loser) = isFirst ? (self, other) : (other, self)

        var result = winner
        result.clock = clock.merged(with: other.clock)
        if hash == otherHash {
            result.mergeRules = max(mergeRules, other.mergeRules)
        } else if newer == nil {
            result.mergeRules = MergeRules.settling(self, other, own: rules).mark
        }
        if deletions.marks != winner.deletions {
            result.deletions = deletions.marks
        }
        result.pages = Self.order(winner.pages, loser.pages, pages: pages, missing: missing)
        if newer == nil {
            result.addBookmarksAndTags(of: loser)
        }
        result.removeBookmarksOfUnlistedPages()
        return result
    }

    /// Pages that are in neither list go after the page they are a copy of.
    private static func order(
        _ first: [PageID],
        _ second: [PageID],
        pages: [PageHeader],
        missing: Set<PageID>
    ) -> [PageID] {
        let existing = Set(pages.map(\.id)).union(missing)
        var order = first.filter(existing.contains).woven(with: second.filter(existing.contains))
        let listed = Set(order)
        let unlisted = pages.filter { !listed.contains($0.id) }.sorted { $0.sortKey < $1.sortKey }
        for page in unlisted {
            let original = page.conflictOf.flatMap { order.firstIndex(of: $0) }
            order.insert(page.id, at: original.map { $0 + 1 } ?? order.count)
        }
        return order
    }
}

extension PageHeader {
    fileprivate var sortKey: (String, String) {
        (conflictOf?.description ?? "", id.description)
    }
}
