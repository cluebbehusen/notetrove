import Testing
import UIKit

@testable import NotebookUI

@MainActor
@Suite struct PageMarginsTests {
    /// The width of an iPad mini in portrait, and of a 13-inch iPad Pro.
    private let mini: CGFloat = 744
    private let pro: CGFloat = 1032

    @Test func pagesFillASmallScreenBesideTheTools() {
        #expect(PageMargins(edge: .left).pageWidth(in: mini) == 672)
        #expect(PageMargins(edge: .right).pageWidth(in: mini) == 672)
        #expect(PageMargins(edge: .bottom).pageWidth(in: mini) == 720)
        #expect(PageMargins(edge: .left).pageWidth(in: pro) == 860)
    }

    @Test func theToolsNeverCoverAPageAtTheUsualZoom() {
        for edge in RailEdge.allCases {
            for width in [mini, pro, 1133, 1376] {
                let margins = PageMargins(edge: edge)
                let page = margins.pageWidth(in: width)
                let insets = margins.insets(contentWidth: page, in: width)
                #expect(insets.left + page + insets.right == width)
                #expect(insets.left >= (edge == .left ? 60 : 12))
                #expect(insets.right >= (edge == .right ? 60 : 12))
                #expect(insets.bottom >= (edge == .bottom ? 60 : 12))
            }
        }
    }

    @Test func narrowPagesAreInTheMiddle() {
        let insets = PageMargins(edge: .left).insets(contentWidth: 860, in: pro)
        #expect(insets.left == insets.right)
    }

    @Test func zoomedPagesCanBeScrolledOutFromUnderTheTools() {
        let insets = PageMargins(edge: .right).insets(contentWidth: 3000, in: mini)
        #expect(insets.right == 60)
        #expect(insets.left == 12)
    }
}
