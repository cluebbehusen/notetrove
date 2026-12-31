import CoreGraphics
import Testing

@testable import NotebookUI

@MainActor
@Suite struct PageLayoutTests {
    private let letter = PageLayout.Region(size: CGSize(width: 612, height: 792))
    private let landscape = PageLayout.Region(size: CGSize(width: 1224, height: 792))

    @Test func pagesAreBelowEachOther() {
        let layout = PageLayout([letter, letter])
        #expect(layout.size == CGSize(width: 612, height: 14 + 792 + 14 + 792 + 14))
        #expect(layout.places.map(\.frame.minY) == [14, 820])
        #expect(layout.places.map(\.scale) == [1, 1])
    }

    @Test func oneWidePageDoesNotShrinkTheOthers() {
        let layout = PageLayout([letter, landscape, letter])
        #expect(layout.size.width == 612)
        #expect(layout.places[1].frame == CGRect(x: 0, y: 820, width: 612, height: 396))
        #expect(layout.places[1].scale == 0.5)
        #expect(layout.places[1].contentPoint(CGPoint(x: 1224, y: 792)) == CGPoint(x: 612, y: 1216))
        #expect(layout.places[2].scale == 1)
    }

    @Test func aNarrowPageIsInTheMiddle() {
        let layout = PageLayout([letter, letter, PageLayout.Region(size: CGSize(width: 300, height: 400))])
        #expect(layout.places[2].frame.midX == 306)
        #expect(layout.places[2].scale == 1)
    }

    @Test func findsWhatCanBeSeen() {
        let layout = PageLayout([letter, letter, letter])
        #expect(layout.pages(in: CGRect(x: 0, y: 0, width: 612, height: 800)) == 0..<1)
        #expect(layout.pages(in: CGRect(x: 0, y: 700, width: 612, height: 1000)) == 0..<3)
        #expect(layout.pages(in: CGRect(x: 0, y: 808, width: 612, height: 10)) == 1..<1)
        #expect(layout.pages(in: CGRect(x: 0, y: 5000, width: 612, height: 10)) == 3..<3)
        #expect(layout.pages(in: CGRect(x: 0, y: -900, width: 612, height: 10)) == 0..<0)
    }

    @Test func findsTheNearestPage() {
        let layout = PageLayout([letter, letter])
        #expect(layout.page(at: CGPoint(x: 0, y: -50)) == 0)
        #expect(layout.page(at: CGPoint(x: 300, y: 810)) == 0)
        #expect(layout.page(at: CGPoint(x: 300, y: 817)) == 1)
        #expect(layout.page(at: CGPoint(x: 300, y: 9000)) == 1)
    }

    @Test func anEmptyLayoutHasNoPages() {
        let layout = PageLayout([])
        #expect(layout.page(at: .zero) == nil)
        #expect(layout.pages(in: CGRect(x: 0, y: 0, width: 612, height: 800)).isEmpty)
        #expect(layout.size.width == 612)
    }

    // MARK: Canvases

    @Test func aCanvasIsAsWideAsThePages() {
        let canvas = PageLayout.Region(canvasWith: CGRect(x: -2000, y: -500, width: 3000, height: 1500))
        let place = PageLayout([letter, canvas]).places[1]
        #expect(place.frame.width == 612 && place.frame.minX == 0)
        #expect(place.region == CGRect(x: -2036, y: -536, width: 3072, height: 1572))
        // Its middle is in the middle, whatever its coordinates are.
        #expect(place.contentPoint(CGPoint(x: -500, y: 250)) == CGPoint(x: 306, y: place.frame.midY))
        #expect(
            place.beginning(at: CGPoint(x: -500, y: 250)).contentPoint(.zero) == CGPoint(x: 306, y: place.frame.midY)
        )
    }

    /// However little or much there is on it, and in whatever direction.
    @Test(arguments: [
        nil, CGRect(x: 90, y: 90, width: 5, height: 5), CGRect(x: 0, y: 0, width: 9000, height: 100),
        CGRect(x: 0, y: 0, width: 100, height: 9000),
    ])
    func aCanvasIsNeitherFlatNorEndless(extent: CGRect?) {
        let region = PageLayout.Region(canvasWith: extent).rect
        #expect((0.39...1.31).contains(region.height / region.width) && region.width >= 612)
        #expect(extent.map(region.contains) ?? true)
    }

    @Test func aNotebookOfCanvasesHasTheUsualWidth() {
        #expect(PageLayout([.init(canvasWith: nil), .init(canvasWith: nil)]).size.width == 612)
    }
}
