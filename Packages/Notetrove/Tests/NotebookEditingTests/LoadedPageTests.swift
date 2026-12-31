import NotebookFormat
import NotebookStore
import Testing

@testable import NotebookEditing

@MainActor
@Suite struct LoadedPageTests {
    private static func ink(_ number: Int, isLocked: Bool = false) -> JSONValue {
        .object([
            "type": .string("ink"), "id": .string("aaaaaaaa-0000-4000-8000-00000000000\(number)"),
            "locked": .bool(isLocked), "strokes": JSONValue([]),
        ])
    }

    private func page(_ items: JSONValue...) -> LoadedPage {
        LoadedPage(Page(id: PageID(), width: 600, height: 800, background: .ruled(on: .letter), items: items))
    }

    @Test func lockedLayersAreNotChanged() throws {
        var page = page(Self.ink(1), Self.ink(2, isLocked: true))
        let locked = try #require(page.layers.last)
        #expect(locked.isLocked)
        let new = try stroke(1)
        #expect(throws: OutdatedChangeError.self) { try page.apply(.adding(new, to: locked)) }
        let layer = try #require(page.layer(forHighlights: false))
        #expect(!layer.isLocked)
        try page.apply(.adding(new, to: layer))
        #expect(page.layers.map(\.strokes.count) == [1, 0])
    }

    @Test func aPageWithOnlyLockedLayersHasNoPlaceForStrokes() {
        let page = page(Self.ink(1, isLocked: true))
        #expect(page.layer(forHighlights: false) == nil)
        #expect(page.editableLayers.isEmpty)
        #expect(page.layers.count == 1)
    }

    /// Other software can have put a filled shape above all ink.
    @Test func newInkIsNeverCovered() throws {
        let box = JSONValue.object(shape(x: 10, y: 10, width: 50, height: 50).fields)
        var page = page(Self.ink(1), box)
        for number in 1...2 {
            let change = try #require(page.adding([try stroke(UInt32(number))], forHighlights: false))
            try page.apply(change)
        }
        #expect(page.layers.map(\.strokes.count) == [0, 2])
        #expect(page.contents.items.count == 3)
        // A highlight goes to the only layer there is, as long as it can be seen there.
        #expect(page.adding([try stroke(3)], forHighlights: true) == .ink(.adding(try stroke(3), to: page.layers[1])))
        page = self.page(Self.ink(1), box)
        try page.apply(try #require(page.adding([try stroke(1)], forHighlights: true)))
        #expect(page.layer(forHighlights: true)?.isMultiplied == true)
        #expect(self.page(Self.ink(1, isLocked: true)).adding([try stroke(1)], forHighlights: false) == nil)
    }

    /// The new page would show the same page of the PDF otherwise.
    @Test func aPageAfterAPDFPageHasOnlyItsPaper() async throws {
        let session = try await Setting().session()
        let first = try #require(session.pageList.pages.first)
        let file = try #require(AssetName(String(repeating: "a", count: 64) + ".pdf"))
        let background = Background(color: .black, asset: Background.Asset(file: file))
        let scan = Page.empty(width: 500, height: 700, background: background)
        #expect(session.perform(.insertPage(scan, index: 1)))
        session.addPage(after: scan.id)
        let new = try #require(session.pages[session.pageList.pages[2]]?.loaded)
        #expect(session.pageList.pages.first == first)
        #expect(new.page.width == 500)
        #expect(new.contents.background.asset == nil)
        #expect(new.contents.background.color == .black)
    }
}
