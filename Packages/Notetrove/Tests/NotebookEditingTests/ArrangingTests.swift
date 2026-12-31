import NotebookFormat
import NotebookGeometry
import Testing

@testable import NotebookEditing

/// Three boxes, a line between the first two, a note inside of the first, and one beside them.
@MainActor
@Suite struct ArrangingTests {
    private let boxes = [
        shape(x: 100, y: 100, width: 100, height: 60), shape(x: 300, y: 130, width: 100, height: 60),
        shape(x: 480, y: 100, width: 60, height: 60),
    ]
    private let line: PageConnector
    private let setting: Setting
    private let session: NotebookSession
    private let id: PageID

    init() async throws {
        line = connect(boxes[0], boxes[1])
        setting = try Setting()
        session = try await setting.session()
        id = try #require(session.pageList.pages.first)
        session.add(boxes.map(PageItem.shape) + [.connector(line)], to: id)
        try session.write(try stroke(1, x: 120, y: 110))
        try session.write(try stroke(2, x: 220, y: 300))
    }

    private var page: LoadedPage {
        get throws { try #require(session.pages[id]?.loaded) }
    }

    private var all: PageSelection {
        PageSelection(strokes: [StrokeID(value: 1), StrokeID(value: 2)], items: Set(boxes.map(\.id) + [line.id]))
    }

    private func perform(_ changes: [ContentChange]) throws {
        #expect(session.perform(.contents([id: changes])))
        #expect(try page.contents == page.page.contents && page.isEditable)
    }

    private var frames: [PageRect] {
        get throws { try page.editableShapes.map(\.frame) }
    }

    private func connectors() throws -> [PageConnector] {
        try page.contents.items.flatMap(\.nested).compactMap(\.connector)
    }

    // MARK: Places

    @Test func alignsShapesWithTheirWriting() async throws {
        try perform(try page.aligning(all, with: all, .bottom))
        #expect(try frames.map(\.y) == [130, 130, 130])
        #expect(try connectors().map(\.path.text) == ["M200 160L300 160"])
        let strokes = try page.layers.flatMap(\.strokes)
        #expect(strokes.map(\.transform.f) == [30, 0])
        await session.undo()
        #expect(try frames == boxes.map(\.frame))
        // They have the same place already.
        #expect(try page.aligning(PageSelection(items: [boxes[0].id, boxes[2].id]), with: all, .top).isEmpty)
    }

    @Test func distributesShapes() throws {
        try perform(try page.distributing(all, with: all, .horizontal))
        #expect(try frames.map(\.x) == [100, 290, 480])
    }

    /// A small box in a large one isn't aligned with it.
    @Test func whatIsInsideMovesWithTheOuterOne() throws {
        let small = shape(x: 110, y: 110, width: 20, height: 20)
        session.add([.shape(small)], to: id)
        var selection = all
        selection.items.insert(small.id)
        #expect(try page.units(of: selection).map(\.id) == boxes.map(\.id))
        try perform(try page.aligning(selection, with: selection, .right))
        #expect(try frames.map(\.x) == [440, 440, 480, 450])
    }

    /// The first box has a line in its group to the second one, and stays where it is.
    @Test func whatStaysKeepsItsLines() throws {
        let (changes, group) = try #require(try page.grouping(PageSelection(items: [boxes[0].id, line.id])))
        try perform(changes)
        let selection = PageSelection(items: [group, boxes[2].id])
        try perform(try page.aligning(selection, with: selection, .left))
        #expect(try page.shapes[boxes[2].id]?.frame.x == 100)
        #expect(try connectors().first?.to.item == boxes[1].id)
    }

    /// A copy lies on top of its original, and the note in the middle belongs to the original only.
    @Test func whatBelongsToSomethingElseStays() throws {
        let copy = shape(x: 110, y: 100, width: 100, height: 60)
        session.add([.shape(copy)], to: id)
        let selection = PageSelection(items: [copy.id, boxes[2].id])
        try perform(try page.aligning(selection, with: selection, .right))
        #expect(try page.shapes[copy.id]?.frame.x == 440)
        #expect(try page.layers.flatMap(\.strokes).map(\.transform.e) == [0, 0])
    }

    // MARK: Order

    @Test func bringsItemsToTheFrontAndBack() throws {
        try perform(try page.ordering(PageSelection(items: [boxes[0].id, boxes[1].id]), toFront: true))
        #expect(try page.contents.items.prefix(4).map(\.id) == [boxes[2].id, line.id, boxes[0].id, boxes[1].id])
        #expect(try page.ordering(PageSelection(items: [boxes[1].id]), toFront: true).isEmpty)
        try perform(try page.ordering(PageSelection(items: [boxes[1].id]), toFront: false))
        #expect(try page.contents.items.first?.id == boxes[1].id)
        #expect(try page.layers.flatMap(\.strokes).count == 2)
    }

    /// Someone draws a frame around what is there already, and fills it.
    @Test func aFillGoesBelowWhatIsInside() async throws {
        let frame = shape(x: 280, y: 80, width: 280, height: 200)
        session.add([.shape(frame)], to: id)
        let before = try page.contents
        try perform(try page.filling(PageSelection(items: [frame.id, boxes[0].id]), with: .white))
        // The line leads to a box in the frame.
        let ids = [boxes[0].id, frame.id, boxes[1].id, boxes[2].id, line.id]
        let items = try page.contents.items
        #expect(items.prefix(5).map(\.id) == ids && items.count == before.items.count)
        #expect(items.compactMap(\.shape?.fill) == [.white, .white])
        #expect(try page.filling(PageSelection(items: [frame.id]), with: .white).isEmpty)
        // A locked box can be covered as well.
        try perform(try page.locking(PageSelection(items: [boxes[2].id]), true))
        let last = shape(x: 470, y: 90, width: 80, height: 80)
        session.add([.shape(last)], to: id)
        try perform(try page.filling(PageSelection(items: [last.id]), with: .white))
        #expect(try page.contents.items[3...4].map(\.id) == [last.id, boxes[2].id])
        for _ in 0..<3 { await session.undo() }
        // Someone can have changed the order since.
        try perform(try page.ordering(PageSelection(items: [frame.id]), toFront: true))
        try perform(try page.filling(PageSelection(items: [frame.id]), with: .black))
        try perform(try page.filling(PageSelection(items: [frame.id]), with: nil))
        #expect(try page.contents.items[4].id == frame.id)
        for _ in 0..<4 { await session.undo() }
        #expect(try page.contents == before)
    }

    /// The same frame, but someone has put everything into a group before.
    @Test func aFillGoesBelowWhatIsInsideOfItsGroup() throws {
        let frame = shape(x: 280, y: 80, width: 280, height: 200)
        session.add([.shape(frame)], to: id)
        let selection = PageSelection(items: Set(boxes.map(\.id) + [frame.id]))
        let (changes, group) = try #require(try page.grouping(selection))
        try perform(changes)
        try perform(try page.filling(PageSelection(items: [group]), with: .white))
        let nested = try #require(try page.editableItems.first { $0.id == group }).nested.compactMap(\.shape)
        #expect(nested.map(\.id) == [boxes[0].id, frame.id, boxes[1].id, boxes[2].id])
        #expect(nested.allSatisfy { $0.fill == .white })
    }

    // MARK: Locks

    @Test func lockedItemsStayUntilTheyAreUnlocked() throws {
        let selection = PageSelection(items: [boxes[0].id, line.id])
        try perform(try page.locking(selection, true))
        #expect(try page.editableItems.map(\.id) == [boxes[1].id, boxes[2].id])
        #expect(try page.moving(selection, by: .translation(x: 5, y: 5)).isEmpty)
        #expect(try page.existing(selection) == selection)
        #expect(try page.locking(selection, true).isEmpty)
        try perform(try page.locking(selection, false))
        #expect(try page.editableItems.count == 4)
    }

    /// Other software can lock something in a group.
    @Test func aGroupWithSomethingLockedIsLocked() throws {
        var box = boxes[0]
        box.isLocked = true
        let ink = Page.inkLayer(forHighlights: false).object.map { layer in
            var layer = layer
            layer["locked"] = .bool(true)
            return JSONValue.object(layer)
        }
        let json = PageGroup.json(members: [.object(box.fields)] + [ink].compactMap(\.self))
        let item = try #require(PageItem(json))
        let page = LoadedPage(Page(id: PageID(), width: 600, height: 800, items: [json]))
        #expect(page.selectableItems == [item] && page.editableItems.isEmpty)
        let selection = PageSelection(items: [item.id])
        var unlocked = page
        for change in page.locking(selection, false) { try unlocked.apply(change) }
        #expect(unlocked.editableItems.count == 1 && unlocked.contents == unlocked.page.contents)
    }

    // MARK: Groups

    @Test func groupsAndUngroups() async throws {
        let before = try page
        #expect(before.canGroup(all) && !before.canGroup(PageSelection(items: [line.id])))
        #expect(!before.canGroup(PageSelection(strokes: all.strokes)))
        #expect(before.grouping(PageSelection(items: [line.id])) == nil)
        let (changes, group) = try #require(before.grouping(all))
        try perform(changes)
        let item = try #require(try page.editableItems.first)
        #expect(item.id == group && item.nested.count == 6)
        // The note inside of the first box stays where it can be erased.
        #expect(try page.layers.flatMap(\.strokes).map(\.id.value) == [1])
        let all = try page.includingContents(of: PageSelection(items: [group]))
        #expect(all.strokes == [StrokeID(value: 1)])

        let (more, members) = try #require(try page.ungrouping(group))
        try perform(more)
        #expect(members.items == self.all.items && members.strokes.count == 1)
        #expect(try page.editableItems == before.editableItems)
        #expect(try page.layers.flatMap(\.strokes).count == 2)
        #expect(try page.ungrouping(group) == nil)
        await session.undo()
        await session.undo()
        #expect(try page.contents == before.contents)
    }

    @Test func aGroupMovesAndIsCopiedAsAWhole() throws {
        let (changes, id) = try #require(try page.grouping(PageSelection(items: [boxes[0].id, line.id])))
        try perform(changes)
        let place = PageTransform.translation(x: 0, y: 100)
        try perform(try page.moving(PageSelection(items: [id]), by: place))
        #expect(try page.shapes[boxes[0].id]?.frame.y == 200)
        // The line is attached to a box outside of the group.
        #expect(try connectors().map(\.path.text) == ["M200 230L300 260"])
        #expect(try connectors().first?.to == .free(PagePoint(x: 300, y: 260)))

        let page = try page
        let copied = page.changes(of: PageSelection(items: [id]), strokes: { [$0] }) { item in
            [
                item,
                item.copy(as: ItemID(), newID: StrokeID.random).moved(
                    by: place,
                    with: page.nestedIDs(of: PageSelection(items: [id]))
                ),
            ]
        }
        try perform(copied)
        let groups = try self.page.editableItems.filter { $0.shape == nil }
        #expect(groups.count == 2 && Set(groups.flatMap(\.nested).map(\.id)).count == 6)
        let copy = try #require(groups[1].nested.compactMap(\.connector).first)
        #expect(
            copy.from.item == groups[1].nested.compactMap(\.shape).first?.id && copy.path.text == "M200 330L300 360"
        )
    }

    /// The box is outside of the group, and the line to it is inside.
    @Test func linesInAGroupFollow() throws {
        let (changes, _) = try #require(try page.grouping(PageSelection(items: [boxes[0].id, line.id])))
        try perform(changes)
        try perform(try page.moving(PageSelection(items: [boxes[1].id]), by: .translation(x: 20, y: 0)))
        #expect(try connectors().map(\.path.text) == ["M200 130L320 160"])
        #expect(try connectors().first?.to.item == boxes[1].id)
    }

    /// Everything that can be seen of a group counts, and not the empty box around it.
    @Test func aGroupIsWhereItsMembersAre() throws {
        let (changes, group) = try #require(try page.grouping(PageSelection(items: [boxes[0].id, line.id])))
        try perform(changes)
        let boxes = try page.visibleBoxes(of: PageSelection(items: [group]))
        #expect(boxes.count == 2 && boxes[0] == PageRect(x: 99, y: 99, width: 102, height: 62))
        let ink = Page.inkLayer(forHighlights: false, strokes: [try stroke(3), try stroke(4, x: 500, y: 700)])
        let notes = try #require(PageItem(PageGroup.json(members: [ink])))
        let page = LoadedPage(Page(id: PageID(), width: 600, height: 800, items: [notes.json].compactMap(\.self)))
        #expect(page.visibleBoxes(of: PageSelection(items: [notes.id])).count == 2)
    }

    /// All ink has to share one layer there.
    @Test func highlightsStayBelowTheWriting() throws {
        func layer(_ number: UInt32, isHighlight: Bool) throws -> JSONValue {
            Page.inkLayer(forHighlights: isHighlight, strokes: [try stroke(number)])
        }
        let group = PageGroup.json(
            members: [.object(boxes[0].fields), try layer(1, isHighlight: true), try layer(2, isHighlight: false)]
        )
        let notes = Page.inkLayer(forHighlights: false)
        var page = LoadedPage(Page(id: PageID(), width: 600, height: 800, items: [group, notes]))
        let (changes, members) = try #require(page.ungrouping(page.contents.items[0].id))
        for change in changes { try page.apply(change) }
        #expect(page.layers.count == 1 && members.strokes.count == 2 && page.layers[0].strokes.count == 2)
        #expect(page.contents == page.page.contents)
    }

    @Test func aGroupHasOneColor() throws {
        let loose = PageSelection(strokes: [StrokeID(value: 2)], items: [boxes[0].id, line.id])
        let (changes, id) = try #require(try page.grouping(loose))
        try perform(changes)
        try perform(try page.changes(of: PageSelection(items: [id]), strokes: { [$0] }) { [$0.colored(.white)] })
        let nested = try #require(try page.editableItems.first { $0.id == id }).nested
        #expect(nested.compactMap(\.shape?.stroke?.color) == [.white])
        #expect(nested.compactMap(\.connector?.stroke.color) == [.white])
        guard case .ink(let layer)? = nested.last else {
            Issue.record("the note isn't in the group")
            return
        }
        #expect(layer.strokes.map(\.color) == [.white])
    }

    @Test func aGroupGoesToAnotherPage() throws {
        let loose = PageSelection(strokes: [StrokeID(value: 2)], items: [boxes[0].id, line.id])
        let (changes, group) = try #require(try page.grouping(loose))
        try perform(changes)
        session.addPage(after: id)
        let target = session.pageList.pages[1]
        let other = try #require(session.pages[target]?.loaded)
        let selection = try page.includingContents(of: PageSelection(items: [group]))
        let transfer = try #require(PageTransfer(of: selection, from: try page, to: other, place: .identity))
        #expect(session.perform(transfer.change))
        let moved = try #require(session.pages[target]?.loaded)
        #expect(moved.isEditable && moved.editableItems.map(\.id) == [group])
        #expect(moved.layers.flatMap(\.strokes).map(\.id.value) == [1])
    }
}
