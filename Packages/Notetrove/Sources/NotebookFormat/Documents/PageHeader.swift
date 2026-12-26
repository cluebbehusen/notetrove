/// What decides about the place of a page in its notebook, without its contents.
public struct PageHeader: Hashable, Sendable {
    public let id: PageID
    public let clock: VersionVector
    public let conflictOf: PageID?

    public init(_ page: Page) {
        id = page.id
        clock = page.clock
        conflictOf = page.conflictOf
    }
}
