import NotebookFormat
import NotebookGeometry
import Testing

@testable import NotebookEditing

/// A page with a box, a smaller box in it, a circle next to them, and four strokes. Two of these are in the large box.
@MainActor
@Suite struct PageSelectionTests {
    private let large = shape(x: 100, y: 100, width: 200, height: 200)
    private let small = shape(x: 200, y: 200, width: 60, height: 60)
    private let circle = shape(.ellipse, x: 400, y: 100, width: 100, height: 100)
    private let setting: Setting
    private let session: NotebookSession
    private let id: PageID

    init() async throws {
        setting = try Setting()
        session = try await setting.session()
        id = try #require(session.pageList.pages.first)
        session.add([large, small, circle], to: id)
        // Inside, inside the small box, across the edge of the large box, and outside.
        for (number, place) in [(120.0, 120.0), (210, 210), (290, 150), (500, 500)].enumerated() {
            try session.write(try stroke(UInt32(number + 1), x: place.0, y: place.1))
        }
    }

    private var page: LoadedPage {
        get throws { try #require(session.pages[id]?.loaded) }
    }

    private func strokes(_ ids: UInt32...) -> Set<StrokeID> {
        Set(ids.map(StrokeID.init))
    }

    @Test func newShapesLieBelowTheInk() throws {
        let kinds = try page.contents.items.map { item in
            switch item {
            case .ink: "ink"
            case .shape: "shape"
            default: "other"
            }
        }
        #expect(kinds == ["shape", "shape", "shape", "ink", "ink"])
        #expect(try page.layers.map(\.index) == [3, 4])
        #expect(try page.contents == page.page.contents)
        let empty = LoadedPage(Page(id: PageID(), width: 100, height: 100, items: []))
        #expect(ItemChange.adding([.object(large.fields)], to: empty).inserted.map(\.index) == [0])
    }

    @Test func aTapFindsTheLineBeforeTheArea() throws {
        let page = try page
        #expect(page.item(at: PagePoint(x: 102, y: 150), radius: 4)?.id == large.id)
        #expect(page.item(at: PagePoint(x: 150, y: 180), radius: 4)?.id == large.id)
        #expect(page.item(at: PagePoint(x: 230, y: 230), radius: 4)?.id == small.id)
        #expect(page.item(at: PagePoint(x: 405, y: 105), radius: 4) == nil)
        #expect(page.item(at: PagePoint(x: 450, y: 101), radius: 4)?.id == circle.id)
    }

    /// The text of a line is beside it.
    @Test func aTapOnATextFindsItsLine() throws {
        var line = PageConnector(
            from: PagePoint(x: 100, y: 500),
            to: PagePoint(x: 300, y: 500),
            stroke: LineStyle(color: .black, width: 2)
        )
        line.label = ItemText("sends", color: .black).withLines([
            .init(paragraph: 0, range: 0..<5, x: 180, baseline: 485, width: 40)
        ])
        session.add([.connector(line)], to: id)
        #expect(try page.item(at: PagePoint(x: 200, y: 480), radius: 4)?.id == line.id)
        #expect(try page.item(at: PagePoint(x: 120, y: 480), radius: 4) == nil)
    }

    @Test func whatIsInAShapeBelongsToIt() throws {
        let page = try page
        let all = page.includingContents(of: PageSelection(items: [large.id]))
        #expect(all == PageSelection(strokes: strokes(1, 2), items: [large.id, small.id]))
        #expect(page.includingContents(of: PageSelection(items: [small.id])).strokes == strokes(2))
        #expect(page.includingContents(of: PageSelection(items: [circle.id])).strokes.isEmpty)
        let ink = PageSelection(strokes: strokes(4))
        #expect(page.includingContents(of: ink) == ink)
        #expect(page.includingContents(of: PageSelection(strokes: strokes(1), items: [large.id])) == all)
    }

    /// The part of the stroke that was outside is erased.
    @Test func onlyWhatIsLeftOfAStrokeCounts() throws {
        let points = [StrokePoint(x: 50, y: 150, width: 2), StrokePoint(x: 180, y: 150, width: 2)]
        var rest = try #require(Stroke(id: StrokeID(value: 9), ink: .pen, color: .black, points: points))
        try session.write(rest)
        let box = PageSelection(items: [large.id])
        #expect(try !page.includingContents(of: box).strokes.contains(rest.id))
        rest.mask = StrokeMask(path: try #require(PathData("M120 140L190 140L190 160L120 160Z")))
        let changes = try page.changes(
            of: PageSelection(strokes: [rest.id]),
            strokes: { _ in [rest] },
            items: { [$0] }
        )
        #expect(session.perform(.contents([id: changes])))
        #expect(try page.includingContents(of: box).strokes.contains(rest.id))
    }

    @Test func theBoxIsAroundEverything() throws {
        let page = try page
        #expect(page.bounds(of: PageSelection()) == nil)
        #expect(page.bounds(of: PageSelection(items: [large.id])) == PageRect(x: 99, y: 99, width: 202, height: 202))
        let both = try #require(page.bounds(of: PageSelection(strokes: strokes(4), items: [large.id])))
        #expect(both.x == 99 && both.width > 420)
    }

    @Test func movesInOneStep() async throws {
        let page = try page
        let selection = page.includingContents(of: PageSelection(items: [large.id]))
        let place = PageTransform.translation(x: 10, y: 20)
        let changes = page.moving(selection, by: place)
        #expect(session.perform(.contents([id: changes])))
        #expect(session.shapes(on: id).map(\.frame.x) == [110, 210, 400])
        #expect(try session.ids() == [1, 2, 3, 4])
        let trace = try #require(self.page.bounds(of: PageSelection(strokes: strokes(1))))
        #expect(abs(trace.x - 129) < 0.01 && abs(trace.y - 139) < 0.01)
        await session.undo()
        #expect(try self.page == page)
        await session.redo()
        #expect(session.shapes(on: id).map(\.frame.x) == [110, 210, 400])
        #expect(try self.page.contents == self.page.page.contents)
    }

    @Test func deletesAndSavesShapes() async throws {
        let page = try page
        let selection = PageSelection(strokes: strokes(4), items: [large.id, circle.id])
        let changes = page.changes(of: selection, strokes: { _ in [] }, items: { _ in [] })
        #expect(session.perform(.contents([id: changes])))
        #expect(session.shapes(on: id) == [small])
        #expect(try self.page.existing(selection).isEmpty)
        #expect(
            try self.page.existing(PageSelection(strokes: strokes(1, 4), items: [small.id, large.id]))
                == PageSelection(strokes: strokes(1), items: [small.id])
        )
        #expect(await session.close())
        let again = try await setting.session()
        #expect(again.shapes(on: id) == [small])
        #expect(try again.ids() == [1, 2, 3])
    }

    @Test func whatStaysTheSameIsNoChange() throws {
        let selection = PageSelection(strokes: strokes(1, 2), items: [large.id, small.id])
        #expect(try page.changes(of: selection, strokes: { [$0] }, items: { [$0] }).isEmpty)
        let one = try page.changes(of: selection, strokes: { [$0] }, items: { $0.id == small.id ? [] : [$0] })
        #expect(one == [.items(try #require(ItemChange.replacing([small.id: []], on: try page)))])
    }

    /// Nobody could read a page with numbers that the format doesn't allow.
    @Test func nothingGoesTooFarAway() throws {
        let id = try #require(session.pageList.pages.first)
        let before = try #require(session.pages[id]?.loaded)
        let all = PageSelection(strokes: Set(before.layers.flatMap(\.strokes).map(\.id)))
        #expect(!all.isEmpty)
        let far = before.moving(all, by: .translation(x: 1_000_001, y: 0))
        #expect(!session.perform(.contents([id: far])) && session.pages[id]?.loaded == before)
        #expect(session.perform(.contents([id: before.moving(all, by: .translation(x: 999_000, y: 0))])))
    }

    @Test func outdatedChangesAreRefused() throws {
        let page = try page
        let change = try #require(ItemChange.replacing([large.id: []], on: page))
        #expect(session.perform(.contents([id: [.items(change)]])))
        #expect(!session.perform(.contents([id: [.items(change)]])))
        #expect(ItemChange.replacing([ItemID(): []], on: page) == nil)
        let damaged = ItemChange(
            removed: [],
            inserted: [Placed(index: 0, element: .object(["type": .string("shape")]))]
        )
        #expect(!session.perform(.contents([id: [.items(damaged)]])))
        let before = try self.page
        let locked = LoadedPage(Page(id: PageID(), width: 100, height: 100, items: [.null]))
        var copy = locked
        #expect(throws: OutdatedChangeError.self) { try copy.apply(.items(change)) }
        #expect(try self.page == before)
    }

    @Test func lockedItemsCanOnlyBeSelected() throws {
        var locked = circle
        locked.isLocked = true
        let future = JSONValue.object(["type": .string("future"), "id": .string(ItemID().description)])
        let items = [
            .object(large.fields), .object(locked.fields), PageGroup.json(members: [.object(small.fields)]),
            PageGroup.json(members: [future]), future,
        ]
        let page = LoadedPage(Page(id: PageID(), width: 600, height: 800, items: items))
        #expect(page.selectableItems.map(\.id) == page.contents.items.prefix(3).map(\.id))
        #expect(page.editableItems.map(\.id) == [large.id, page.contents.items[2].id])
        #expect(page.item(at: PagePoint(x: 450, y: 100), radius: 4)?.id == circle.id)
    }
}
