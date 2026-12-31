import NotebookEditing
import NotebookFormat
import NotebookGeometry
import NotebookRender
import Testing
import UIKit

@testable import NotebookUI

/// Typing in shapes and on connectors.
@MainActor
@Suite struct TypingTests {
    private let setting: PagesSetting
    private let pages: PagesController
    private let box: PageShape
    private let line: PageConnector

    init() async throws {
        setting = try PagesSetting()
        pages = try await setting.pages()
        box = try setting.addBox(PageRect(x: 100, y: 100, width: 120, height: 60), in: pages)
        var line = PageConnector(
            from: PagePoint(x: 220, y: 130),
            to: PagePoint(x: 420, y: 130),
            stroke: LineStyle(color: .black, width: 2)
        )
        line.from = .attached(box.id, at: PagePoint(x: 1, y: 0.5))
        self.line = line
        try setting.add(.connector(line), in: pages)
    }

    private var view: LabelView? {
        pages.scrollView.subviews.lazy.compactMap { $0 as? LabelView }.first
    }

    private func type(_ text: String) throws {
        let view = try #require(view)
        view.text = text
        pages.selection.labels.textViewDidChange(view)
    }

    private func tap(_ x: Double, _ y: Double) throws {
        let place = try setting.place(x, y, in: pages)
        pages.lasso.pen(.began, [place])
        pages.lasso.pen(.ended, [place])
    }

    private func label() throws -> ItemText? {
        try setting.shapes(in: pages).first?.label
    }

    @Test func aSecondTapBeginsToType() async throws {
        try tap(100, 120)
        #expect(pages.selection.selection?.shape != nil && view == nil)
        try tap(100, 120)
        #expect(view != nil && pages.selection.labels.isTyping && pages.editor.selection == nil)
        try type("Orders")
        #expect(try label() == nil, "it is only part of the page when someone has finished")
        try tap(500, 600)
        #expect(try label()?.plainText == "Orders" && view == nil)
        await pages.session.undo()
        #expect(try label() == nil)
        // Two taps with some time between them only select.
        try tap(100, 120)
        try await Task.sleep(for: .milliseconds(450))
        try tap(100, 120)
        #expect(view == nil)
    }

    @Test func theTextIsWhereItWillBe() throws {
        pages.scrollView.zoomScale = 2
        try tap(100, 120)
        pages.selection.perform(.type)
        try type("Orders")
        let view = try #require(view)
        let middle = pages.content.convert(view.center, from: pages.scrollView)
        let expected = try setting.place(160, 130, in: pages)
        #expect(hypot(middle.x - expected.x, middle.y - expected.y) < 1)
        let size = try #require(view.font).pointSize
        pages.scrollView.zoomScale = 4
        pages.scrollViewDidZoom(pages.scrollView)
        #expect(abs((view.font?.pointSize ?? 0) - 2 * size) < 0.01)
    }

    /// The shape gets taller while someone types, and its line follows.
    @Test func aLongTextMakesRoom() async throws {
        try tap(100, 120)
        pages.selection.perform(.type)
        try type("The service for all orders\nof every customer\nin the world")
        #expect(try setting.shapes(in: pages).first?.frame.height == 60)
        #expect((pages.selection.labels.item?.shape?.frame.height ?? 0) > 70)
        #expect(await pages.session.finishWriting())
        let shape = try #require(try setting.shapes(in: pages).first)
        #expect(shape.frame.height > 70 && shape.frame.y == 100)
        #expect(try setting.connectors(in: pages).first?.path.points.first?.y == shape.frame.center.y)
        // A smaller shape would cut it off.
        try setting.drag((220, shape.frame.y + shape.frame.height), (220, 110), in: pages)
        let smaller = try #require(try setting.shapes(in: pages).first)
        #expect(abs(smaller.frame.height - shape.frame.height) < 0.01)
    }

    @Test func withoutWordsThereIsNoLabel() throws {
        try tap(100, 120)
        pages.selection.perform(.type)
        pages.selection.deselect()
        #expect(try setting.shapes(in: pages).first == box)
        try tap(100, 120)
        pages.selection.perform(.type)
        try type("A")
        pages.selection.deselect()
        try tap(100, 120)
        pages.selection.perform(.type)
        #expect(view?.text == "A")
        try type("  ")
        pages.selection.deselect()
        #expect(try setting.shapes(in: pages).first == box)
    }

    @Test func aLineHasItsTextBesideIt() throws {
        try tap(320, 130)
        #expect(pages.selection.selection?.item?.connector != nil)
        pages.selection.perform(.type)
        try type("sends")
        pages.selection.deselect()
        let label = try #require(try setting.connectors(in: pages).first?.label)
        #expect(label.plainText == "sends" && (label.textBox.map { $0.y + $0.height } ?? 200) < 130)
        // It is still there when the line has moved.
        try setting.drag((100, 120), in: pages)
        try setting.drag((110, 120), (110, 320), in: pages)
        let moved = try #require(try setting.connectors(in: pages).first)
        #expect(moved.path != line.path && moved.label?.plainText == "sends")
        #expect(moved.label?.textBox?.center != label.textBox?.center)
    }

    /// The next tap or drag needs the shape with its new text.
    @Test func typingEndsBeforeSomethingElse() async throws {
        try tap(100, 120)
        pages.selection.perform(.type)
        try type("Orders")
        try setting.drag((110, 150), (110, 350), in: pages)
        let moved = try #require(try setting.shapes(in: pages).first)
        #expect(moved.label?.plainText == "Orders" && moved.frame.y == 300 && view == nil)
        // Again, and without a break between both.
        try tap(100, 320)
        try tap(100, 320)
        #expect(view?.text == "Orders")
        try type("Customers")
        try tap(100, 320)
        try tap(100, 320)
        #expect(view?.text == "Customers")
    }

    /// The second tap is near the first one, but on the line.
    @Test func twoTapsOnDifferentThingsOnlySelect() throws {
        try tap(215, 115)
        #expect(pages.selection.selection?.shape != nil)
        try tap(230, 130)
        #expect(pages.selection.selection?.item?.connector != nil && view == nil)
    }

    @Test func aTurnedTriangleHasItsTextInside() throws {
        var triangle = PageShape(
            kind: .triangle,
            frame: PageRect(x: 200, y: 400, width: 200, height: 160),
            stroke: LineStyle(color: .black, width: 2)
        )
        triangle.rotation = 90
        try setting.add(.shape(triangle), in: pages)
        pages.selection.select(
            PageSelection(items: [triangle.id]),
            on: try #require(pages.pageViews.values.first { $0.page == pages.session.pageList.pages[0] })
        )
        pages.selection.perform(.type)
        try type("Orders")
        let center = try #require(view).center
        let place = triangle.turn.applied(to: triangle.textArea.center)
        let expected = pages.scrollView.convert(try setting.place(place.x, place.y, in: pages), from: pages.content)
        #expect(hypot(center.x - expected.x, center.y - expected.y) < 1)
    }

    @Test func aShapeStaysWideEnoughForItsText() throws {
        try tap(100, 120)
        pages.selection.perform(.type)
        try type("W")
        pages.selection.deselect()
        try tap(100, 120)
        try setting.drag((220, 130), (105, 130), in: pages)
        let shape = try #require(try setting.shapes(in: pages).first)
        #expect(shape.frame.width > 20 && shape.canHold(shape.label))
    }

    @Test func atTheEndOfThePageAShapeGrowsUpward() throws {
        let low = try setting.addBox(PageRect(x: 300, y: 740, width: 120, height: 40), in: pages)
        try tap(300, 760)
        pages.selection.perform(.type)
        try type("A\nB\nC\nD\nE")
        #expect(pages.session.isTyping)
        pages.selection.deselect()
        #expect(!pages.session.isTyping)
        let shape = try #require(try setting.shapes(in: pages).first { $0.id == low.id })
        #expect(shape.frame.y + shape.frame.height == 780 && shape.frame.height > 90)
    }

    /// Another device deletes the shape in the meantime.
    @Test func aShapeThatIsGoneTakesNoText() async throws {
        try tap(100, 120)
        pages.selection.perform(.type)
        try type("Orders")
        let page = pages.session.pageList.pages[0]
        let loaded = try #require(pages.session.pages[page]?.loaded)
        let changes = loaded.changes(of: PageSelection(items: [box.id]), strokes: { [$0] }, items: { _ in [] })
        #expect(pages.session.perform(.contents([page: changes])))
        pages.selection.labels.finish()
        #expect(try setting.shapes(in: pages).isEmpty && view == nil)
        #expect(pages.editor.hasLostStroke)
    }
}
