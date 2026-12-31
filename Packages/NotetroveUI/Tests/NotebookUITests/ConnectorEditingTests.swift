import NotebookEditing
import NotebookFormat
import NotebookGeometry
import Testing
import UIKit

@testable import NotebookUI

/// Making connectors between two boxes, and changing them.
@MainActor
@Suite struct ConnectorEditingTests {
    private let setting: PagesSetting
    private let pages: PagesController
    private let first: PageShape
    private let second: PageShape

    init() async throws {
        setting = try PagesSetting()
        pages = try await setting.pages()
        first = try setting.addBox(PageRect(x: 50, y: 100, width: 100, height: 60), in: pages)
        second = try setting.addBox(PageRect(x: 350, y: 100, width: 100, height: 60), in: pages)
    }

    private var connector: PageConnector {
        get throws { try #require(try setting.connectors(in: pages).first) }
    }

    /// From the right side of the first box to the left side of the second.
    private func connect() throws {
        try setting.sketch([(155, 128), (345, 133)], in: pages)
        #expect(pages.sketch.makeShape())
        pages.sketch.pen(.ended, [])
    }

    // MARK: Drawing

    @Test func aLineBetweenBoxesAttachesToBoth() async throws {
        try connect()
        let line = try connector
        #expect(line.from == .attached(first.id, at: PagePoint(x: 1, y: 0.5)))
        #expect(line.to == .attached(second.id, at: PagePoint(x: 0, y: 0.5)))
        #expect(line.path.text == "M150 130L350 130" && line.end == .none)
        #expect(try setting.strokes(on: 0, in: pages).isEmpty)
        await pages.session.undo()
        #expect(try setting.connectors(in: pages).isEmpty)
        #expect(try setting.strokes(on: 0, in: pages).count == 1)
    }

    @Test func anArrowKeepsItsHead() throws {
        try setting.sketch([(200, 300), (300, 300), (280, 288), (300, 300), (280, 312)], in: pages)
        #expect(pages.sketch.makeShape())
        pages.sketch.pen(.ended, [])
        let arrow = try connector
        #expect(arrow.end == .arrow && arrow.start == .none)
        #expect(arrow.from.item == nil && arrow.to.item == nil)
        #expect(abs(arrow.ends[1].x - 300) < 3 && arrow.ends[1].y == arrow.ends[0].y)
    }

    @Test func theEndFollowsThePenAndLetsGo() throws {
        try setting.sketch([(155, 130), (250, 130)], in: pages)
        #expect(pages.sketch.makeShape())
        // On to the second box, and away from it.
        pages.sketch.pen(.moved, [try setting.place(350, 130, in: pages)])
        pages.sketch.pen(.moved, [try setting.place(350, 300, in: pages)])
        pages.sketch.pen(.ended, [])
        let line = try connector
        #expect(line.from.item == first.id && line.to.item == nil)
        #expect(line.ends[1].distance(to: PagePoint(x: 344, y: 300)) < 3)
        // Another one ends at the box.
        try setting.sketch([(155, 130), (250, 130)], in: pages)
        #expect(pages.sketch.makeShape())
        pages.sketch.pen(.moved, [try setting.place(352, 131, in: pages)])
        pages.sketch.pen(.ended, [])
        #expect(try setting.connectors(in: pages).last?.to.item == second.id)
    }

    /// It begins below the middle of the side and is attached there.
    @Test func aBranchIsLevelWithItsStart() throws {
        try setting.sketch([(155, 137), (280, 139)], in: pages)
        #expect(pages.sketch.makeShape())
        pages.sketch.pen(.ended, [])
        #expect(try connector.path.text.hasPrefix("M150 130L280"))
        #expect(try connector.ends[1].y == 130)
    }

    /// The line ends beside the middle of a side, and then goes on to another shape.
    @Test func theTipStaysAtThePen() throws {
        let small = try setting.addBox(PageRect(x: 200, y: 400, width: 40, height: 40), in: pages)
        let large = try setting.addBox(PageRect(x: 200, y: 250, width: 200, height: 100), in: pages)
        try setting.sketch([(275, 60), (275, 246)], in: pages)
        #expect(pages.sketch.makeShape())
        pages.sketch.pen(.moved, [try setting.place(275, 253, in: pages)])
        pages.sketch.pen(.moved, [try setting.place(240, 420, in: pages)])
        pages.sketch.pen(.ended, [])
        #expect(try connector.to.item == small.id && large.id != small.id)
    }

    /// Someone was writing a letter and only stopped to think.
    @Test func undoBringsBackEverythingThatWasDrawn() async throws {
        try setting.sketch([(300, 300), (300, 400)], in: pages)
        #expect(pages.sketch.makeShape())
        for x in [320.0, 350] { pages.sketch.pen(.moved, [try setting.place(x, 400, in: pages)]) }
        pages.sketch.pen(.ended, [try setting.place(380, 400, in: pages)])
        await pages.session.undo()
        let stroke = try #require(try setting.strokes(on: 0, in: pages).first)
        #expect(stroke.points.last.map { abs($0.x - 380) < 1 && abs($0.y - 400) < 1 } == true)
    }

    /// Both ends are next to the middle of the same side.
    @Test func aLineAlongASideStaysALine() throws {
        try setting.sketch([(80, 98), (120, 98)], in: pages)
        #expect(pages.sketch.makeShape())
        pages.sketch.pen(.ended, [])
        #expect(try connector.ends[0].distance(to: connector.ends[1]) > 10)
    }

    // MARK: Changing

    @Test func aConnectorFollowsItsBox() async throws {
        try connect()
        try setting.drag((350, 110), in: pages)
        try setting.drag((400, 130), (400, 330), in: pages)
        #expect(try connector.path.text == "M150 130L350 330")
        try setting.drag((456, 366), (506, 366), in: pages)
        #expect(try setting.shapes(in: pages)[1].frame.width == 150)
        #expect(try connector.path.text == "M150 130L350 330")
        await pages.session.undo()
        await pages.session.undo()
        #expect(try connector.path.text == "M150 130L350 130")
    }

    @Test func itsEndsCanBeMoved() throws {
        try connect()
        try setting.drag((250, 131), in: pages)
        #expect(pages.selection.selection?.item?.id == (try connector.id))
        #expect(pages.editor.selectionStyle?.connector == (try connector))
        try setting.drag((348, 130), (250, 300), in: pages)
        #expect(try connector.to == .free(PagePoint(x: 250, y: 300)))
        // Back to the lower side of the same box.
        try setting.drag((250, 300), (400, 163), in: pages)
        #expect(try connector.to == .attached(second.id, at: PagePoint(x: 0.5, y: 1)))
        #expect(try connector.from.item == first.id)
    }

    @Test func aMovedLineLetsGoOfItsBoxes() throws {
        try connect()
        try setting.drag((250, 131), in: pages)
        try setting.drag((250, 130), (250, 330), in: pages)
        #expect(try connector.path.text == "M150 330L350 330")
        #expect(try connector.from.item == nil && connector.to.item == nil)
    }

    /// Its handles nearly touch each other.
    @Test func aShortLineCanBeHeldAtItsEnds() throws {
        let line = PageConnector(
            from: PagePoint(x: 300, y: 400),
            to: PagePoint(x: 310, y: 400),
            stroke: LineStyle(color: .black, width: 2)
        )
        try setting.add(.connector(line), in: pages)
        try setting.drag((305, 400), in: pages)
        try setting.drag((313, 400), (400, 400), in: pages)
        #expect(try connector.path.text == "M300 400L400 400")
    }

    /// The box around the line is still on the page, and the line isn't.
    @Test func aLineCannotBeMovedOutOfSight() throws {
        var line = PageConnector(
            from: PagePoint(x: 200, y: 300),
            to: PagePoint(x: 300, y: 400),
            stroke: LineStyle(color: .black, width: 2)
        )
        line.route = .orthogonal
        try setting.add(.connector(line.routed(among: [:])), in: pages)
        let path = try connector.path
        let corner = path.points[1]
        try setting.drag(((corner.x + 200) / 2, (corner.y + 300) / 2), in: pages)
        let goal = corner.x == 200 ? (-48.0, 740.0) : (560.0, -48.0)
        try setting.drag(((corner.x + 200) / 2, (corner.y + 300) / 2), goal, in: pages)
        #expect(try connector.path == path)
    }

    @Test func theBarChangesTheWayAndTheHeads() async throws {
        try connect()
        #expect(pages.editor.selectionStyle?.connector == nil)
        try setting.drag((250, 131), in: pages)
        pages.selection.perform(.look(.toggleHead(atStart: false)))
        #expect(try connector.end == .arrow)
        pages.selection.perform(.look(.toggleHead(atStart: true)))
        pages.selection.perform(.look(.toggleHead(atStart: false)))
        #expect(try connector.start == .arrow && connector.end == .none)
        pages.selection.perform(.look(.route(.orthogonal)))
        #expect(try connector.route == .orthogonal)
        #expect(pages.editor.selectionStyle?.connector == (try connector))
        // With right angles it goes around when a box is moved.
        pages.selection.deselect()
        try setting.drag((350, 110), in: pages)
        try setting.drag((400, 130), (400, 330), in: pages)
        #expect(try connector.path.text == "M150 130L250 130L250 330L350 330")
        #expect(pages.editor.selectionStyle?.connector == nil)
    }

    @Test func aDeletedBoxLeavesItsConnector() throws {
        try connect()
        try setting.drag((350, 110), in: pages)
        pages.selection.perform(.delete)
        #expect(try setting.shapes(in: pages).map(\.id) == [first.id])
        #expect(try connector.to == .free(PagePoint(x: 350, y: 130)))
    }

    @Test func theEraserRemovesALine() throws {
        try connect()
        pages.eraser.pen(.began, [try setting.place(250, 100, in: pages)])
        pages.eraser.pen(.ended, [try setting.place(250, 160, in: pages)])
        #expect(try setting.connectors(in: pages).isEmpty)
        #expect(try setting.shapes(in: pages).count == 2)
    }
}
