import CoreGraphics
import TestSupport
import Testing

@testable import NotebookFormat
@testable import NotebookRender

@Suite struct PageChangesTests {
    private func stroke(_ number: UInt32, x: Double = 10) throws -> Stroke {
        let points = [StrokePoint(x: x, y: 10, width: 2), StrokePoint(x: x + 20, y: 20, width: 2)]
        return try #require(Stroke(id: StrokeID(value: number), ink: .pen, color: .black, points: points))
    }

    private func contents(_ strokes: [Stroke], grouped: [Stroke] = [], frame: Double = 100) -> PageContents {
        func ink(_ id: ItemID, _ index: Int, _ strokes: [Stroke]) -> PageItem {
            .ink(
                InkLayer(
                    id: id,
                    index: index,
                    isForHighlights: false,
                    isMultiplied: false,
                    isLocked: false,
                    strokes: strokes
                )
            )
        }
        return PageContents(
            isCanvas: false,
            width: 600,
            height: 800,
            background: Background(),
            items: [
                ink(.numbered(1), 0, strokes),
                .group(PageGroup(id: .numbered(2), fields: [:], members: [], items: [ink(.numbered(3), 0, grouped)])),
                .other(.numbered(4), frame: PageRect(x: 0, y: 0, width: frame, height: 20)),
            ],
            damage: []
        )
    }

    @Test func findsAddedRemovedAndChangedStrokes() throws {
        let old = contents([try stroke(1), try stroke(2), try stroke(3)])
        let new = contents([try stroke(1), try stroke(2, x: 50), try stroke(4)])
        #expect(new.changes(since: old) == PageSelection(strokes: Set([2, 3, 4].map(StrokeID.init(value:)))))
        #expect(new.changes(since: new) == PageSelection())
    }

    @Test func aGroupIsDrawnAsAWhole() throws {
        let old = contents([try stroke(1)], grouped: [try stroke(2)])
        let group = PageSelection(items: [.numbered(2)])
        #expect(contents([try stroke(1)], grouped: []).changes(since: old) == group)
        #expect(contents([try stroke(1)], grouped: [try stroke(2, x: 50)]).changes(since: old) == group)
        #expect(contents([try stroke(1)], grouped: [try stroke(2)], frame: 200).changes(since: old) == nil)
    }

    // MARK: Shapes

    private func shape(_ id: Int, x: Double = 0) -> JSONValue {
        let frame = PageRect(x: x, y: 0, width: 20, height: 20)
        return .object(PageShape(id: .numbered(id), kind: .ellipse, frame: frame, stroke: nil).fields)
    }

    private func page(_ items: JSONValue..., width: Double = 100) -> PageContents {
        Page(id: .numbered(1), width: width, height: 100, items: items).contents
    }

    private let ink: JSONValue = ["type": "ink", "id": "eeeeeeee-0000-4000-8000-000000000009", "strokes": []]

    @Test func findsAddedRemovedAndChangedShapes() {
        let old = page(shape(1), shape(2), shape(3), ink)
        #expect(
            page(shape(1), shape(2, x: 5), shape(4), ink).changes(since: old)?.items == [
                .numbered(2), .numbered(3), .numbered(4),
            ]
        )
        #expect(old.changes(since: old) == PageSelection())
    }

    @Test func anotherOrderNeedsTheWholePage() {
        let old = page(shape(1), shape(2), ink)
        #expect(page(shape(2), shape(1), ink).changes(since: old) == nil)
        #expect(page(shape(1), shape(2)).changes(since: old) == nil)
        #expect(page(shape(1), shape(2), ink, width: 200).changes(since: old) == nil)
        let highlights: JSONValue = [
            "type": "ink", "id": "eeeeeeee-0000-4000-8000-000000000009", "blend": "multiply", "strokes": [],
        ]
        #expect(page(shape(1), shape(2), highlights).changes(since: old) == nil)
    }

    @InkRendering @Test func shapesHaveBoxesOfTheirOwn() {
        let picture = PagePicture(page(shape(1), shape(2, x: 50), ink))
        #expect(picture.bounds(of: PageSelection(items: [.numbered(2)])) == CGRect(x: 50, y: 0, width: 20, height: 20))
        #expect(picture.bounds(of: PageSelection(items: [.numbered(1), .numbered(2)]))?.width == 70)
        #expect(picture.bounds(of: PageSelection(items: [.numbered(7)])) == nil)
        let grouped = PagePicture(page(PageGroup.json(id: .numbered(4), members: [shape(1), shape(2, x: 50)]), ink))
        #expect(grouped.bounds(of: PageSelection(items: [.numbered(4)]))?.width == 70)
    }
}
