public import NotebookFormat
public import NotebookStore
import Synchronization

/// A page in memory, both as it is stored and as it can be drawn.
public struct LoadedPage: Hashable, Sendable {
    public private(set) var page: Page
    public private(set) var contents: PageContents
    /// Different for every change, so that a drawing or a saved version can be compared with the current one. A page
    /// that was deleted and came back doesn't start again.
    public private(set) var revision = LoadedPage.nextRevision()

    private static let revisions = Atomic(0)
    private static func nextRevision() -> Int {
        revisions.add(1, ordering: .relaxed).newValue
    }

    /// The revision says when something was loaded, and not what it is.
    public static func == (first: LoadedPage, second: LoadedPage) -> Bool {
        first.page == second.page && first.contents == second.contents
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(page)
    }

    init(_ page: Page) {
        self.page = page
        contents = page.contents
    }

    /// A page with damaged parts is only shown. Writing it again would make the damage look intended.
    public var isEditable: Bool {
        contents.damage.isEmpty
    }

    public var layers: [InkLayer] {
        contents.items.compactMap { if case .ink(let layer) = $0 { layer } else { nil } }
    }

    /// The layers that aren't locked.
    public var editableLayers: [InkLayer] {
        layers.filter { !$0.isLocked }
    }

    /// The layer for new strokes, `nil` if the page has none of this kind.
    public func layer(forHighlights: Bool) -> InkLayer? {
        editableLayers.last { $0.isForHighlights == forHighlights }
    }

    /// Makes the change in both forms of the page.
    mutating func apply(_ change: InkChange) throws(OutdatedChangeError) {
        guard isEditable, let layer = editableLayers.first(where: { $0.index == change.layer }),
            // Nobody could read a stroke that was moved too far.
            change.inserted.allSatisfy(\.element.transform.canBeStored)
        else {
            throw OutdatedChangeError()
        }
        let strokes = try change.applied(to: layer.strokes)
        contents = contents.replacingStrokes(of: layer, with: strokes)
        page.replaceStrokes(inLayer: layer.index, with: strokes, removed: Set(change.removed.map(\.element.id)))
        revision = Self.nextRevision()
    }

    /// Makes the change in both forms of the page.
    mutating func apply(_ change: ContentChange) throws(OutdatedChangeError) {
        switch change {
        case .ink(let change): try apply(change)
        case .items(let change): try apply(change)
        }
    }

    private mutating func apply(_ change: ItemChange) throws(OutdatedChangeError) {
        guard isEditable else { throw OutdatedChangeError() }
        let items = try page.items.replacing(change.removed, with: change.inserted)
        // Reading only the new items is much quicker than reading all strokes of the page again.
        var parts = contents.items
        for placed in change.removed.reversed() {
            parts.remove(at: placed.index)
        }
        for placed in change.inserted {
            guard let item = PageItem(placed.element) else { throw OutdatedChangeError() }
            parts.insert(item, at: placed.index)
        }
        page.items = items
        contents = contents.replacingItems(with: parts)
        revision = Self.nextRevision()
    }

    mutating func setClock(_ clock: VersionVector) {
        page.clock = clock
    }
}

/// What the app can show in the place of a page.
public enum PagePresentation: Hashable, Sendable {
    case loading
    case ready(LoadedPage)
    /// There is no file yet. It may be on another device, or on its way.
    case missing
    case unusable(FileProblem.Reason)

    /// Reading and checking a dense page takes a few milliseconds, which would be noticed while scrolling.
    @concurrent
    static func make(from state: PageState) async -> PagePresentation {
        switch state {
        case .ready(let page): .ready(LoadedPage(page))
        case .missing: .missing
        case .unusable(let reason): .unusable(reason)
        }
    }

    public var loaded: LoadedPage? {
        if case .ready(let page) = self { page } else { nil }
    }

    /// Whether it is certain that there is no canvas to show.
    public var isNoCanvas: Bool {
        switch self {
        case .loading: false
        case .ready(let page): !page.page.isCanvas
        case .missing, .unusable: true
        }
    }
}
