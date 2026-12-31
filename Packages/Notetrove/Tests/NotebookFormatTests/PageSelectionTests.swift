import NotebookFormat
import TestSupport
import Testing

@Suite struct PageSelectionTests {
    private let source = Page(
        id: .numbered(1),
        width: 100,
        height: 100,
        items: [
            [
                "type": "shape", "id": "eeeeeeee-0000-4000-8000-000000000001", "kind": "ellipse",
                "frame": [0, 0, 9, 9],
            ], ["type": "group", "id": "eeeeeeee-0000-4000-8000-000000000002", "items": []],
            [
                "type": "ink", "id": "eeeeeeee-0000-4000-8000-000000000003",
                "strokes": [stroke(1, x: 0, y: 0), stroke(2, x: 0, y: 0)],
            ],
        ]
    )

    private var page: PageContents { source.contents }

    private func parts(of contents: PageContents) -> ([ItemID], [UInt32]) {
        let strokes = contents.items.flatMap { item -> [UInt32] in
            if case .ink(let layer) = item { layer.strokes.map(\.id.value) } else { [] }
        }
        return (contents.items.map(\.id), strokes)
    }

    @Test func canBeKeptOrRemoved() {
        let selection = PageSelection(strokes: [StrokeID(value: 1)], items: [.numbered(1)])
        #expect(parts(of: page.keeping(selection)) == ([.numbered(1), .numbered(3)], [1]))
        #expect(parts(of: page.removing(selection)) == ([.numbered(2), .numbered(3)], [2]))
        #expect(page.removing(PageSelection()) == page)
        let both = PageSelection(strokes: [StrokeID(value: 1), StrokeID(value: 2)], items: [.numbered(1)])
        let second = PageSelection(strokes: [StrokeID(value: 2)])
        #expect(both.subtracting(selection) == second && second.union(selection) == both)
        #expect(PageSelection().isEmpty && !selection.isEmpty && !PageSelection(items: [.numbered(1)]).isEmpty)
    }

    @Test func aPageKnowsItsItemsAndStrokes() {
        #expect(source.itemIDs == [.numbered(1), .numbered(2), .numbered(3)])
        #expect(source.strokeIDs.map(\.value) == [1, 2])
    }

    @Test func anItemCanBeReadOnItsOwn() {
        #expect(PageItem(["type": "future", "id": "eeeeeeee-0000-4000-8000-000000000001"])?.id == .numbered(1))
        #expect(PageItem(["type": "ink", "id": "eeeeeeee-0000-4000-8000-000000000001"]) == nil)
        let damaged: JSONValue = [
            "type": "ink", "id": "eeeeeeee-0000-4000-8000-000000000001", "strokes": [["id": "00000001"]],
        ]
        #expect(PageItem(damaged) == nil)
    }
}
