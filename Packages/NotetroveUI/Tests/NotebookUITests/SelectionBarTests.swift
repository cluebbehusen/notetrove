import CoreGraphics
import Testing

@testable import NotebookUI

@MainActor
@Suite struct SelectionBarTests {
    private let size = CGSize(width: 834, height: 1210)

    /// The lower edge of the bar.
    private func end(of selection: CGRect, tools: RailEdge) -> CGFloat {
        SelectionBar.position(for: selection, in: size, tools: tools).y + SelectionBar.height / 2
    }

    @Test(arguments: RailEdge.allCases) func isAboveTheSelection(_ tools: RailEdge) {
        #expect(end(of: CGRect(x: 300, y: 600, width: 100, height: 50), tools: tools) < 600)
    }

    @Test(arguments: RailEdge.allCases) func isBelowIfThereIsNoRoomAbove(_ tools: RailEdge) {
        let selection = CGRect(x: 300, y: 60, width: 100, height: 50)
        #expect(end(of: selection, tools: tools) - SelectionBar.height > selection.maxY)
    }

    /// Also for a selection that is partly out of sight, or as large as the screen.
    @Test(arguments: [
        CGRect(x: 300, y: 1150, width: 100, height: 50), CGRect(x: 300, y: 1190, width: 100, height: 200),
        CGRect(x: 100, y: 20, width: 600, height: 1180),
    ])
    func staysClearOfTheToolsAtTheBottom(_ selection: CGRect) {
        #expect(end(of: selection, tools: .bottom) <= size.height - PageMargins.gutter)
        #expect(end(of: selection, tools: .left) <= size.height)
    }
}
