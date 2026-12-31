import NotebookEditing
import NotebookFormat
import NotebookGeometry
import Testing
import UIKit

@testable import NotebookUI

/// Guides, and everything in the bar and its menu.
@MainActor
@Suite struct ArrangingShapesTests {
    private let setting: PagesSetting
    private let pages: PagesController
    private let first: PageShape
    private let second: PageShape

    init() async throws {
        setting = try PagesSetting()
        pages = try await setting.pages()
        first = try setting.addBox(PageRect(x: 50, y: 100, width: 100, height: 60), in: pages)
        second = try setting.addBox(PageRect(x: 350, y: 300, width: 100, height: 60), in: pages)
    }

    private func frames() throws -> [PageRect] {
        try setting.shapes(in: pages).map(\.frame)
    }

    private var both: PageSelection { PageSelection(items: [first.id, second.id]) }

    private func select(_ selection: PageSelection) throws {
        let view = try #require(pages.pageViews[pages.session.pageList.pages[0]])
        pages.selection.select(selection, on: view)
    }

    // MARK: Guides

    @Test func aMovedShapeLinesUp() throws {
        try setting.drag((350, 310), in: pages)
        // Three points too low, and two too far to the right.
        try setting.drag((400, 330), (102, 463), in: pages)
        #expect(try frames()[1] == PageRect(x: 50, y: 433, width: 100, height: 60))
        try setting.drag((100, 460), (400, 132), in: pages)
        #expect(try frames()[1].y == 100)
    }

    @Test func guidesCanBeTurnedOff() throws {
        pages.settings.snapsToShapes = false
        try setting.drag((350, 310), in: pages)
        try setting.drag((400, 330), (102, 463), in: pages)
        #expect(try frames()[1] == PageRect(x: 52, y: 433, width: 100, height: 60))
    }

    @Test func aHandleLinesUp() throws {
        try setting.drag((350, 310), in: pages)
        // The upper left corner to the lower edge and the right side of the other box.
        try setting.drag((344, 294), (147, 156), in: pages)
        let frame = try frames()[1]
        #expect(frame == PageRect(x: 150, y: 160, width: 300, height: 200))
    }

    /// Someone writes where they want to.
    @Test func writingDoesNotSnap() throws {
        try setting.write(1, x: 200, y: 500, in: pages)
        try setting.drag((300, 500), in: pages)
        try setting.drag((300, 500), (301, 162), in: pages)
        #expect(try setting.strokes(on: 0, in: pages).first?.transform.f == -338)
    }

    // MARK: Looks

    @Test func fillAndLineChangeInOneStep() async throws {
        try select(both)
        pages.selection.perform(.look(.fill(0xDCE8_F8FF)))
        pages.selection.perform(.look(.lineWidth(4.8)))
        pages.selection.perform(.look(.dash(.dashed)))
        for shape in try setting.shapes(in: pages) {
            #expect(shape.fill == PageColor(rgba: 0xDCE8_F8FF))
            #expect(shape.stroke == LineStyle(color: .black, width: 4.8, dash: .dashed))
        }
        #expect(pages.editor.selectionStyle?.line?.width == 4.8)
        pages.selection.perform(.look(.fill(nil)))
        #expect(try setting.shapes(in: pages).allSatisfy { $0.fill == nil })
        for _ in 0..<4 { await pages.session.undo() }
        #expect(try setting.shapes(in: pages) == [first, second])
    }

    // MARK: The menu

    @Test func alignsAndOrders() throws {
        try select(both)
        #expect(pages.editor.selectionStyle?.units == 2 && pages.editor.selectionStyle?.canGroup == true)
        pages.selection.perform(.arrange(.align(.left)))
        #expect(try frames().map(\.x) == [50, 50])
        #expect(pages.selection.selection?.chosen == both)
        try select(PageSelection(items: [first.id]))
        pages.selection.perform(.arrange(.order(toFront: true)))
        #expect(try setting.shapes(in: pages).map(\.id) == [second.id, first.id])
        pages.selection.perform(.arrange(.order(toFront: false)))
        #expect(try setting.shapes(in: pages).map(\.id) == [first.id, second.id])
        _ = try setting.addBox(PageRect(x: 50, y: 500, width: 100, height: 60), in: pages)
        try select(PageSelection(items: Set(try setting.shapes(in: pages).map(\.id))))
        pages.selection.perform(.arrange(.distribute(.vertical)))
        #expect(try frames().map(\.y) == [100, 300, 500])
    }

    /// The first box lands on a note that isn't selected.
    @Test func whatABoxIsPutDownOnDoesNotBelongToIt() async throws {
        try setting.write(1, x: 380, y: 130, width: 40, in: pages)
        try select(both)
        pages.selection.perform(.arrange(.align(.right)))
        #expect(try frames().map(\.x) == [350, 350])
        // It comes back to the note after it was somewhere else.
        pages.selection.perform(.arrange(.align(.bottom)))
        #expect(try frames().map(\.y) == [300, 300])
        await pages.session.undo()
        pages.selection.refresh()
        pages.selection.perform(.group)
        pages.selection.perform(.delete)
        #expect(try setting.shapes(in: pages).isEmpty)
        #expect(try setting.strokes(on: 0, in: pages).count == 1)
    }

    @Test func aGroupIsSelectedAsAWhole() throws {
        try select(both)
        pages.selection.perform(.group)
        let group = try #require(pages.selection.selection?.item)
        #expect(pages.editor.selectionStyle?.isGroup == true && group.nested.count == 3)
        pages.selection.deselect()
        try setting.drag((50, 130), in: pages)
        #expect(pages.selection.selection?.item?.id == group.id)
        try setting.drag((100, 130), (100, 530), in: pages)
        let loaded = try #require(pages.session.pages[pages.session.pageList.pages[0]]?.loaded)
        #expect(Set(loaded.shapes.values.map(\.frame.y)) == [500, 700])
        pages.selection.perform(.ungroup)
        #expect(pages.selection.selection?.chosen == both)
        #expect(try frames().map(\.y) == [500, 700])
    }

    @Test func theEraserLeavesGroupsAlone() throws {
        try select(both)
        pages.selection.perform(.group)
        pages.eraser.pen(.began, [try setting.place(40, 130, in: pages)])
        pages.eraser.pen(.ended, [try setting.place(60, 130, in: pages)])
        let loaded = try #require(pages.session.pages[pages.session.pageList.pages[0]]?.loaded)
        #expect(loaded.shapes.count == 2)
    }

    @Test func aLockedShapeCanOnlyBeUnlocked() throws {
        try select(PageSelection(items: [first.id]))
        pages.selection.perform(.arrange(.lock(true)))
        #expect(pages.editor.selectionStyle?.isLocked == true && pages.selection.selection?.item == nil)
        try setting.drag((100, 130), (300, 530), in: pages)
        #expect(try setting.shapes(in: pages).map(\.id) == [second.id])
        try setting.drag((50, 130), in: pages)
        #expect(pages.selection.selection?.chosen == PageSelection(items: [first.id]))
        pages.selection.perform(.delete)
        pages.selection.perform(.arrange(.lock(false)))
        #expect(try frames().map(\.x) == [50, 350])
        #expect(pages.selection.selection?.item?.id == first.id)
    }

    @Test func copiesOfAGroupStayTogether() throws {
        var line = PageConnector(
            from: PagePoint(x: 0, y: 0),
            to: PagePoint(x: 1, y: 1),
            stroke: LineStyle(color: .black, width: 2)
        )
        line.from = .attached(first.id, at: PagePoint(x: 1, y: 0.5))
        line.to = .attached(second.id, at: PagePoint(x: 0, y: 0.5))
        try setting.add(.connector(line.routed(among: [first.id: first, second.id: second])), in: pages)
        try select(PageSelection(items: both.items.union([line.id])))
        pages.selection.perform(.group)
        pages.selection.perform(.duplicate)
        let copy = try #require(pages.selection.selection?.item)
        let connector = try #require(copy.nested.compactMap(\.connector).first)
        let shapes = copy.nested.compactMap(\.shape).map(\.id)
        #expect(shapes.count == 2 && [connector.from.item, connector.to.item] == shapes)
    }
}
