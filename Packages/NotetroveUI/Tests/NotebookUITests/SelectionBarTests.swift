import CoreGraphics
import NotebookEditing
import NotebookFormat
import Testing

@testable import NotebookUI

@MainActor
@Suite struct SelectionBarTests {
    private let size = CGSize(width: 834, height: 1210)

    private func bar(_ items: PageItem...) -> SelectionBar {
        let style = SelectionStyle(
            items: items,
            isAlone: items.count == 1,
            isLocked: false,
            units: items.count,
            canGroup: false
        )
        return SelectionBar(isDark: false, style: items.isEmpty ? nil : style) { _ in }
    }

    /// The lower edge of the bar.
    private func end(of selection: CGRect, tools: RailEdge) -> CGFloat {
        bar().position(for: selection, in: size, tools: tools).y + SelectionBar.height / 2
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

    /// A connector has the most buttons, and the smallest iPad is 744 points wide.
    @Test func staysOnTheScreen() {
        let line = PageConnector(
            from: PagePoint(x: 0, y: 0),
            to: PagePoint(x: 9, y: 9),
            stroke: LineStyle(color: .black, width: 2)
        )
        let size = CGSize(width: 744, height: 1133)
        for bar in [bar(), bar(.connector(line))] {
            let left = bar.position(for: CGRect(x: 0, y: 600, width: 20, height: 20), in: size, tools: .left).x
            let right = bar.position(for: CGRect(x: 724, y: 600, width: 20, height: 20), in: size, tools: .left).x
            #expect(left > 100 && left <= size.width / 2 && left + right == size.width)
        }
    }

    @Test func knowsWhatIsSelected() {
        var shape = PageShape(
            kind: .ellipse,
            frame: PageRect(x: 0, y: 0, width: 9, height: 9),
            stroke: LineStyle(color: .black, width: 2),
            fill: .white
        )
        let filled = SelectionStyle(items: [.shape(shape)], isAlone: true, isLocked: false, units: 1, canGroup: false)
        #expect(filled.hasShapes && filled.fill == .white && filled.line?.width == 2 && filled.connector == nil)
        shape.stroke = nil
        let plain = SelectionStyle(items: [.shape(shape)], isAlone: true, isLocked: false, units: 1, canGroup: false)
        #expect(plain.line == nil && plain.canBeStyled && !plain.isGroup)
    }
}
