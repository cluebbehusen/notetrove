import NotebookFormat
import NotebookGeometry
import Testing

@testable import NotebookEditing

/// Two boxes next to each other, and a line between them.
@MainActor
@Suite struct DiagramTests {
    private let first = shape(x: 0, y: 0, width: 100, height: 60)
    private let second = shape(x: 300, y: 0, width: 100, height: 60)
    private let line: PageConnector
    private let setting: Setting
    private let session: NotebookSession
    private let id: PageID

    init() async throws {
        line = connect(first, second)
        setting = try Setting()
        session = try await setting.session()
        id = try #require(session.pageList.pages.first)
        session.add([.shape(first), .shape(second), .connector(line)], to: id)
    }

    private var page: LoadedPage {
        get throws { try #require(session.pages[id]?.loaded) }
    }

    private var connectors: [PageConnector] {
        get throws { try page.editableItems.compactMap(\.connector) }
    }

    private func change(_ items: ItemID..., with change: (PageItem) -> [PageItem]) throws {
        let selection = PageSelection(items: Set(items))
        let changes = try page.changes(of: selection, strokes: { [$0] }, items: change)
        #expect(session.perform(.contents([id: changes])))
    }

    @Test func aConnectorFollowsInTheSameStep() async throws {
        #expect(line.path.text == "M100 30L300 30")
        let place = PageTransform.translation(x: 0, y: 100)
        #expect(session.perform(.contents([id: try page.moving(PageSelection(items: [second.id]), by: place)])))
        #expect(try connectors.map(\.path.text) == ["M100 30L300 130"])
        #expect(try page.contents == page.page.contents)
        await session.undo()
        #expect(try connectors == [line])
    }

    @Test func showsWhereConnectorsWillBe() throws {
        let moved = second.moved(by: .translation(x: 10, y: 0))
        let followers = try page.followers(of: [.shape(moved)])
        #expect(followers.compactMap(\.connector?.path.text) == ["M100 30L310 30"])
        #expect(try page.followers(of: [.shape(moved), .connector(line)]).isEmpty)
        // The page has to hide them before anything has moved.
        #expect(try page.followers(of: [.shape(second)]) == [.connector(line)])
    }

    /// Other software can have drawn a line in its own way.
    @Test func aLineOnlyChangesIfItHasTo() throws {
        var own = line
        own.path = try #require(PathData("M100 30Q200 90 300 30"))
        try change(line.id) { _ in [.connector(own)] }
        try change(first.id, line.id) { [$0.colored(.white)] }
        #expect(try connectors.map(\.path) == [own.path])
        #expect(try connectors.map(\.stroke.color) == [.white])
        // Everything moves by the same distance.
        let all = PageSelection(items: [first.id, second.id, line.id])
        let place = PageTransform.translation(x: 5, y: 5)
        #expect(session.perform(.contents([id: try page.moving(all, by: place)])))
        #expect(try connectors.map(\.path.text) == ["M105 35Q205 95 305 35"])
    }

    /// The left side of the first box is where it was.
    @Test func aLineFromTheOtherSideStays() throws {
        var own = PageConnector(from: PagePoint(x: 0, y: 30), to: PagePoint(x: -80, y: 90), stroke: line.stroke)
        own.from = .attached(first.id, at: PagePoint(x: 0, y: 0.5))
        own.path = try #require(PathData("M0 30.1Q-50 0 -80 90"))
        session.add([.connector(own)], to: id)
        try change(first.id) { _ in [.shape(first.resized(to: PageRect(x: 0, y: 0, width: 200, height: 60)))] }
        #expect(try connectors.map(\.path.text) == ["M200 30L300 30", own.path.text])
    }

    @Test func theOutlineNextToThePenIsMeant() throws {
        let small = shape(x: 110, y: 20, width: 20, height: 20)
        session.add([.shape(small)], to: id)
        let page = try page
        func item(_ x: Double) -> ItemID? {
            page.attachment(near: PagePoint(x: x, y: 30), from: PagePoint(x: 105, y: 200), reach: 16)?.shape.id
        }
        #expect(item(102) == first.id && item(108) == small.id && item(120) == small.id && item(250) == nil)
    }

    @Test func aConnectorOutlivesItsShape() async throws {
        try change(second.id) { _ in [] }
        let left = try #require(try connectors.first)
        #expect(left.from == line.from && left.to == .free(PagePoint(x: 300, y: 30)) && left.path == line.path)
        await session.undo()
        #expect(try connectors == [line])
    }

    @Test func copiesAreConnectedToEachOther() throws {
        let distance = PageTransform.translation(x: 0, y: 200)
        let all: Set = [first.id, second.id, line.id]
        try change(first.id, second.id, line.id) {
            [$0, $0.copy(as: ItemID(), newID: StrokeID.random).moved(by: distance, with: all)]
        }
        let shapes = try page.editableShapes
        let copy = try #require(try connectors.last)
        #expect(try connectors.first == line)
        #expect(copy.from.item == shapes[1].id && copy.to.item == shapes[3].id)
        #expect(copy.path.text == "M100 230L300 230")
    }

    @Test func aConnectorAloneLetsGoWhenItMoves() throws {
        let place = PageTransform.translation(x: 0, y: 50)
        #expect(session.perform(.contents([id: try page.moving(PageSelection(items: [line.id]), by: place)])))
        let moved = try #require(try connectors.first)
        #expect(moved.from == .free(PagePoint(x: 100, y: 80)) && moved.to == .free(PagePoint(x: 300, y: 80)))
        #expect(moved.path.text == "M100 80L300 80")
    }

    @Test func anotherRouteOrEndIsDrawnAnew() throws {
        try change(line.id) { item in
            guard case .connector(var connector) = item else { return [item] }
            connector.route = .orthogonal
            connector.to = .free(PagePoint(x: 200, y: 200))
            return [.connector(connector)]
        }
        #expect(try connectors.map(\.path.text) == ["M100 30L200 30L200 200"])
    }

    // MARK: What belongs together

    @Test func connectorsBetweenSelectedShapesBelongToThem() throws {
        let both = PageSelection(items: [first.id, second.id])
        #expect(try page.includingContents(of: both).items == [first.id, second.id, line.id])
        #expect(try page.includingContents(of: PageSelection(items: [first.id])).items == [first.id])
    }

    @Test func theFreeEndDecidesAboutALooseConnector() throws {
        let frame = shape(x: 280, y: -50, width: 200, height: 200)
        func arrow(to end: PagePoint) -> PageConnector {
            var arrow = PageConnector(from: PagePoint(x: 0, y: 0), to: end, stroke: line.stroke)
            arrow.from = .attached(second.id, at: PagePoint(x: 0.5, y: 1))
            return arrow.routed(among: [second.id: second])
        }
        let (inside, outside) = (arrow(to: PagePoint(x: 350, y: 100)), arrow(to: PagePoint(x: 350, y: 400)))
        let loose = PageConnector(from: PagePoint(x: 300, y: 100), to: PagePoint(x: 400, y: 120), stroke: line.stroke)
        session.add([.shape(frame), .connector(inside), .connector(outside), .connector(loose)], to: id)
        let all = try page.includingContents(of: PageSelection(items: [frame.id]))
        #expect(all.items == [frame.id, second.id, inside.id, loose.id])
    }

    @Test func aTapFindsALine() throws {
        #expect(try page.item(at: PagePoint(x: 200, y: 32), radius: 4)?.id == line.id)
        #expect(try page.item(at: PagePoint(x: 200, y: 60), radius: 4) == nil)
        #expect(try page.bounds(of: PageSelection(items: [line.id])) == PageRect(x: 99, y: 29, width: 202, height: 2))
    }

    // MARK: To another page

    @Test func connectorsGoAlongOrStay() async throws {
        session.addPage(after: id)
        let target = session.pageList.pages[1]
        func transfer(_ items: ItemID...) throws -> PageTransfer {
            let selection = PageSelection(items: Set(items))
            let other = try #require(session.pages[target]?.loaded)
            let page = try page
            return try #require(
                PageTransfer(of: page.includingContents(of: selection), from: page, to: other, place: .identity)
            )
        }
        #expect(session.perform(try transfer(second.id).change))
        #expect(try connectors.map(\.to) == [.free(PagePoint(x: 300, y: 30))])
        await session.undo()
        #expect(await session.redo() == target)
        await session.undo()
        #expect(session.perform(try transfer(first.id, second.id).change))
        #expect(try page.editableItems.isEmpty)
        #expect(session.pages[target]?.loaded?.editableItems.compactMap(\.connector) == [line])

        // The names are taken there now.
        session.add([.shape(first), .shape(second), .connector(line)], to: id)
        #expect(session.perform(try transfer(first.id, second.id).change))
        let items = try #require(session.pages[target]?.loaded).editableItems
        let copy = try #require(items.compactMap(\.connector).last)
        #expect(copy.id != line.id && copy.items == Set(items.suffix(3).compactMap(\.shape).map(\.id)))
    }
}
