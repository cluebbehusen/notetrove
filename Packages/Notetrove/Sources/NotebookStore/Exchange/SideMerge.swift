import NotebookFormat

/// Merges the versions that the files of two sides contain.
struct SideMerge {
    let mine: NotebookVersions
    let theirs: NotebookVersions

    /// Pages for which there is a single version, in its place on both sides.
    var unchanged: [PageHeader] {
        mine.pages.compactMap { id, versions in
            guard let version = versions.first, let other = theirs.pages[id]?.first, version.isInPlace, other.isInPlace,
                Set((versions + (theirs.pages[id] ?? [])).map(\.digest)).count == 1
            else { return nil }
            return version.header
        }
    }

    /// The versions that have to be loaded for merging.
    static func changed(in side: NotebookVersions, unchanged: [PageHeader]) -> [PageVersion] {
        let unchanged = Set(unchanged.map(\.id))
        return side.pages.filter { !unchanged.contains($0.key) }.values.flatMap(\.self)
    }

    func merged(
        myPages: [FileEntry: Page],
        theirPages: [FileEntry: Page],
        pageList: PageList
    ) throws(DifferentNotebooksError) -> (Notebook, notes: [MergeNote]) {
        let unchanged = unchanged
        let (mine, myNotes) = try Self.notebook(from: mine, myPages, pageList: pageList, unchanged: unchanged)
        let (theirs, theirNotes) = try Self.notebook(from: theirs, theirPages, pageList: pageList, unchanged: unchanged)
        let (merged, notes) = try mine.merged(with: theirs, unchanged: unchanged)
        return (merged, (myNotes + theirNotes).filter { !notes.contains($0) } + notes)
    }

    /// One notebook from all versions of one side. More than one version of a document is rare. A sync service that has
    /// noticed a conflict keeps both, and then this is where they are merged.
    static func notebook(
        from versions: NotebookVersions,
        _ loaded: [FileEntry: Page],
        pageList: PageList,
        unchanged: [PageHeader] = []
    ) throws(DifferentNotebooksError) -> (Notebook, notes: [MergeNote]) {
        var result = Notebook(pageList: versions.pageLists.first?.pageList ?? pageList, pages: [:])
        var others: [Notebook] = []
        for version in changed(in: versions, unchanged: unchanged) {
            guard let page = loaded[version.entry] else { continue }
            if result.pages[page.id] == nil {
                result.pages[page.id] = page
            } else {
                others.append(Notebook(pageList: result.pageList, pages: [page.id: page]))
            }
        }
        others += versions.pageLists.dropFirst().map { Notebook(pageList: $0.pageList, pages: [:]) }
        var notes: [MergeNote] = []
        for other in others {
            let (merged, new) = try result.merged(with: other, unchanged: unchanged)
            result = merged
            // Only a few pages are looked at here, so the others aren't missing.
            notes += new.filter { if case .missing = $0 { false } else { !notes.contains($0) } }
        }
        return (result, notes)
    }
}
