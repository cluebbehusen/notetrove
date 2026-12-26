import CoreGraphics
import Testing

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
}
