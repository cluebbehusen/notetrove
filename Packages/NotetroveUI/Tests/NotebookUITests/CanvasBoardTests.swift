import NotebookEditing
import NotebookFormat
import NotebookRender
import Testing
import UIKit

@testable import NotebookUI

/// A canvas without edges, with a circle far from its origin.
@MainActor
@Suite struct CanvasBoardTests {
    private let setting: PagesSetting

    init() throws {
        setting = try PagesSetting()
    }

    /// The part of an open canvas that can be seen, in its own coordinates.
    private func visible(in pages: PagesController) -> CGRect {
        let room = pages.board?.room ?? .zero
        return pages.visibleRect.offsetBy(dx: room.minX, dy: room.minY)
    }

    /// Some things happen in the background.
    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(condition())
    }

    private func write(from start: Double, to end: Double, in pages: PagesController) throws {
        let canvas = pages.session.pageList.pages[1]
        let points = [StrokePoint(x: start, y: 1200, width: 4), StrokePoint(x: end, y: 1200, width: 4)]
        let stroke = try #require(Stroke(id: StrokeID(value: 1), ink: .pen, color: .black, points: points))
        let addition = try #require(pages.session.pages[canvas]?.loaded?.adding([stroke], forHighlights: false))
        #expect(pages.session.perform(.contents([canvas: [addition]])))
        pages.updateProperties()
    }

    @Test func showsEverythingInTheMiddle() async throws {
        let pages = try await setting.canvas()
        let first = visible(in: pages)
        #expect(pages.scrollView.zoomScale == 1)
        #expect(abs(first.midX - 1200) < 1 && abs(first.midY - 1200) < 1)
        // Someone zooms in, and wants to see everything again.
        pages.scrollView.zoomScale = 3
        pages.scrollView.contentOffset.x += 900
        pages.board?.showEverything(isAnimated: false)
        let second = visible(in: pages)
        #expect(abs(second.midX - 1200) < 1 && abs(second.midY - 1200) < 1 && second.width == first.width)
    }

    @Test func aWideCanvasIsShownCompletely() async throws {
        let pages = try await setting.canvas(width: 50_000)
        let shown = visible(in: pages)
        #expect(shown.minX < 1000 && shown.maxX > 51_000 && abs(shown.midY - 1200) < 100)
    }

    /// One screen beyond everything is far enough.
    @Test(arguments: [0.05, 1, 4]) func nobodyGetsLost(zoom: CGFloat) async throws {
        let pages = try await setting.canvas()
        let view = pages.scrollView
        view.zoomScale = zoom
        view.contentOffset = CGPoint(x: -view.contentInset.left, y: -view.contentInset.top)
        let corner = visible(in: pages)
        // Less than a point on the screen.
        let tolerance = 1 / zoom
        #expect(abs(corner.maxX - 999) < tolerance && abs(corner.maxY - 999) < tolerance)
        view.contentOffset = CGPoint(
            x: view.contentSize.width + view.contentInset.right - view.bounds.width,
            y: view.contentSize.height + view.contentInset.bottom - view.bounds.height
        )
        let end = visible(in: pages)
        #expect(abs(end.minX - 1401) < tolerance && abs(end.minY - 1401) < tolerance)
    }

    @Test func someoneCanGoOnWhereTheyHaveWritten() async throws {
        let pages = try await setting.canvas()
        let first = pages.scrollView.contentInset
        try write(from: -500, to: 0, in: pages)
        try await wait { pages.scrollView.contentInset.left == first.left + 1501 }
        #expect(pages.scrollView.contentInset.right == first.right)
    }

    /// It can only be opened there.
    @Test func thePreviewIsNoPageToWriteOn() async throws {
        let pages = try await setting.canvas(isOpen: false)
        let canvas = pages.session.pageList.pages[1]
        let place = try #require(pages.place(of: canvas))
        let middle = place.contentPoint(CGPoint(x: 1200, y: 1200))
        #expect(place.frame.contains(middle))
        #expect(pages.canvasPreview(at: middle) == canvas && pages.editablePage(at: middle) == nil)
        let paper = try setting.place(100, 100, in: pages)
        #expect(pages.canvasPreview(at: paper) == nil && pages.editablePage(at: paper) != nil)
        // Something that is written beside the circle makes the preview larger.
        try write(from: -500, to: 0, in: pages)
        #expect(try #require(pages.place(of: canvas)).region.minX < -500)
    }

    /// Someone has added the canvas while it was open, and closes it.
    @Test func theNotebookShowsTheCanvasThatWasClosed() async throws {
        let pages = try await setting.canvas(isOpen: false)
        pages.view.frame.size.height = 600
        pages.view.layoutIfNeeded()
        pages.isCovered = true
        let new = try #require(pages.session.addCanvas(after: pages.session.pageList.pages[1]))
        pages.editor.revealPage?(new)
        let frame = try #require(pages.place(of: new)).frame
        #expect(pages.visibleRect.contains(CGPoint(x: frame.midX, y: frame.midY)))
        // It can be seen already, so nothing moves.
        let offset = pages.scrollView.contentOffset
        pages.editor.revealPage?(new)
        #expect(pages.scrollView.contentOffset == offset)
    }

    @Test func shapesAreSelectedAndMovedFarAway() async throws {
        let pages = try await setting.canvas()
        let canvas = pages.session.pageList.pages[1]
        let place = try #require(pages.place(of: canvas))
        func drag(_ points: CGPoint...) {
            pages.lasso.pen(.began, [place.contentPoint(points[0])])
            for point in points.dropFirst() { pages.lasso.pen(.moved, [place.contentPoint(point)]) }
            pages.lasso.pen(.ended, [place.contentPoint(points[points.count - 1])])
        }
        drag(CGPoint(x: 1000, y: 1200))
        #expect(pages.selection.selection?.shape != nil)
        // The middle of a page couldn't go there.
        drag(CGPoint(x: 1200, y: 1200), CGPoint(x: -800, y: -300))
        let frame = try #require(pages.session.pages[canvas]?.loaded?.editableShapes.first).frame
        #expect(frame == PageRect(x: -1000, y: -500, width: 400, height: 400))
    }

    /// Other software can use all of the numbers that the format allows.
    @Test func whatIsFarAwayCanBeReached() async throws {
        let pages = try await setting.canvas()
        let before = visible(in: pages)
        pages.session.isPenDown = true
        try write(from: -400_000, to: 30_000, in: pages)
        try await Task.sleep(for: .milliseconds(50))
        #expect(pages.board?.room == PageLayout.canvasRoom(around: nil))
        pages.session.isPenDown = false
        pages.updateProperties()
        try await wait { (pages.board?.room.minX ?? 0) < -400_000 }
        #expect(abs(visible(in: pages).minX - before.minX) < 1 && abs(visible(in: pages).minY - before.minY) < 1)
        #expect(pages.place(of: pages.session.pageList.pages[1])?.region == pages.board?.room)
        pages.board?.showEverything(isAnimated: false)
        #expect(visible(in: pages).minX < -400_000 && visible(in: pages).maxX > 30_000)
    }

    @Test func aCanvasThatIsGoneIsClosed() async throws {
        let pages = try await setting.canvas()
        pages.updateProperties()
        #expect(!pages.editor.isCanvasGone)
        #expect(pages.session.perform(.deletePage(pages.session.pageList.pages[1])))
        pages.updateProperties()
        #expect(!pages.editor.isCanvasGone, "the editor sees by itself that the page isn't in the list anymore")
        #expect(PagePresentation.missing.isNoCanvas && !PagePresentation.loading.isNoCanvas)
    }

    /// Someone goes back while the canvas still zooms out.
    @Test func closingEndsAnAnimation() async throws {
        weak var board: CanvasBoard?
        do {
            let pages = try await setting.canvas()
            board = pages.board
            pages.board?.watch()
            #expect(board != nil)
            pages.viewDidDisappear(false)
        }
        try await wait { board == nil }
    }

    // MARK: Tiles

    private func shown(_ grid: TileGrid) -> [CGRect] {
        (grid.layer.sublayers ?? []).flatMap { $0.sublayers ?? [] }.map(\.frame)
    }

    @Test func onlyWhatIsNearIsDrawn() async throws {
        let page = Page(canvas: PageID(), items: [])
        let grid = TileGrid()
        grid.look(at: CGRect(x: -100, y: -100, width: 800, height: 1000), scale: 2)
        let show = await grid.redraw(nil, with: PagePicture(page.contents), isDark: false)
        show()
        let near = CGRect(x: -100, y: -100, width: 800, height: 1000)
        try await wait(for: { shown(grid).reduce(CGRect.null) { $0.union($1) }.contains(near) })
        #expect(shown(grid).allSatisfy { $0.size == CGSize(width: 256, height: 256) })
        #expect(shown(grid).allSatisfy { $0.intersects(near.insetBy(dx: -800, dy: -1000)) })
        // Nothing is on it.
        #expect((grid.layer.sublayers ?? []).flatMap { $0.sublayers ?? [] }.allSatisfy { $0.contents == nil })
        // Twice as large on the screen, so it takes smaller tiles. The old ones go when the new ones are there.
        grid.look(at: CGRect(x: 0, y: 0, width: 400, height: 500), scale: 4)
        #expect(shown(grid).contains { $0.width == 256 })
        try await wait(for: { !shown(grid).isEmpty && shown(grid).allSatisfy { $0.width == 128 } })
    }
}
