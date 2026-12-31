import Testing
import UIKit

@testable import NotebookUI

@MainActor
@Suite struct EdgeScrollerTests {
    private let visible: ClosedRange<CGFloat> = 100...1000

    private func speed(at position: CGFloat, from start: CGFloat = 500) -> CGFloat {
        EdgeScroller.speed(at: position, from: start, in: visible)
    }

    @Test func scrollsFasterCloserToTheEdge() {
        #expect(speed(at: 500) == 0)
        #expect(speed(at: 150) < 0)
        #expect(speed(at: 110) < speed(at: 150))
        #expect(speed(at: 950) > 0)
        #expect(speed(at: 990) > speed(at: 950))
        // The pen can leave the visible part, for example over the toolbar.
        #expect(speed(at: 20) == speed(at: 100))
    }

    /// Someone picks something up there and doesn't want to go anywhere.
    @Test func whatBeginsAtTheEdgeStaysThere() {
        #expect(speed(at: 125, from: 120) == 0)
        #expect(speed(at: 115, from: 120) == 0)
        #expect(speed(at: 105, from: 120) < 0)
        #expect(speed(at: 980, from: 970) == 0)
        #expect(speed(at: 985, from: 970) > 0)
    }

    @Test func onlyPagesAreCoveredByTheirInsets() {
        let view = UIScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        view.contentInsetAdjustmentBehavior = .never
        view.contentInset = UIEdgeInsets(top: 50, left: 0, bottom: 0, right: 300)
        #expect(EdgeScroller(view).visible == CGRect(x: 0, y: 50, width: 100, height: 550))
        #expect(EdgeScroller(view, isCanvas: true).visible == view.frame)
    }

    @Test func endsWhereThePagesEnd() {
        let view = UIScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        view.contentInsetAdjustmentBehavior = .never
        view.contentSize = CGSize(width: 300, height: 2000)
        view.contentInset.top = 50
        let scroller = EdgeScroller(view)
        #expect(scroller.offset(movedBy: CGPoint(x: 20, y: 20)) == CGPoint(x: 0, y: 20))
        #expect(scroller.offset(movedBy: CGPoint(x: 0, y: -80)) == CGPoint(x: 0, y: -50))
        view.contentSize.width = 1000
        #expect(scroller.offset(movedBy: CGPoint(x: 900, y: 5000)) == CGPoint(x: 600, y: 1400))
    }
}
