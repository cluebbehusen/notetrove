extension Notebook {
    /// The clock of a page after an edit by `device`. Every change to a page has to set it.
    public func nextClock(of page: Page, editedBy device: DeviceID) -> VersionVector {
        page.clock.advanced(by: device, above: pageList.deletions[page.id]?.clock ?? VersionVector())
    }

    /// Removes a page, and records that it was deleted. An edit that another device made meanwhile brings it back.
    public mutating func deletePage(_ id: PageID, by device: DeviceID, at time: String) {
        guard let page = pages.removeValue(forKey: id) else { return }
        let earlier = pageList.deletions[id]?.clock ?? VersionVector()
        let clock = nextClock(of: page, editedBy: device).merged(with: earlier)
        pageList.deletions[id] = PageList.Deletion(clock: clock, time: time)
        pageList.pages.removeAll { $0 == id }
        pageList.removeBookmarksOfUnlistedPages()
        pageList.clock = pageList.clock.advanced(by: device)
    }
}

extension NotebookID {
    /// The id for a duplicate of a notebook that someone has made in a file manager.
    ///
    /// It follows from the name, so that two devices that open the duplicate at the same time give it the same id.
    public func forDuplicate(named name: String) -> NotebookID {
        NotebookID(uuid: ContentHash.uuid(namespace: uuid, name: name))
    }
}

extension PageList {
    /// The same list for a notebook with another id. The two are never merged.
    public func duplicated(as id: NotebookID, by device: DeviceID) -> PageList {
        PageList(original: self, id: id, clock: clock.advanced(by: device))
    }
}
