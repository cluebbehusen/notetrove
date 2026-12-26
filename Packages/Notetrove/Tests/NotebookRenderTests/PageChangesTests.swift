import Testing

@testable import NotebookFormat
@testable import NotebookRender

@Suite struct PageChangesTests {
    private func stroke(_ number: UInt32, x: Double = 10) throws -> Stroke {
        let points = [StrokePoint(x: x, y: 10, width: 2), StrokePoint(x: x + 20, y: 20, width: 2)]
        return try #require(Stroke(id: StrokeID(value: number), ink: .pen, color: .black, points: points))
    }

    private func contents(_ strokes: [Stroke], grouped: [Stroke] = [], frame: Double = 100) -> PageContents {
        func ink(_ index: Int, _ strokes: [Stroke]) -> PageItem {
            .ink(InkLayer(index: index, isForHighlights: false, isMultiplied: false, isLocked: false, strokes: strokes))
        }
        return PageContents(
            width: 600,
            height: 800,
            background: Background(),
            items: [
                ink(0, strokes), .group([ink(0, grouped)]),
                .other(frame: PageRect(x: 0, y: 0, width: frame, height: 20)),
            ],
            damage: []
        )
    }

    @Test func findsAddedRemovedAndChangedStrokes() throws {
        let old = contents([try stroke(1), try stroke(2), try stroke(3)])
        let new = contents([try stroke(1), try stroke(2, x: 50), try stroke(4)])
        #expect(new.changedStrokes(since: old) == Set([2, 3, 4].map(StrokeID.init(value:))))
        #expect(new.changedStrokes(since: new) == [])
    }

    @Test func otherChangesNeedTheWholePage() throws {
        let old = contents([try stroke(1)], grouped: [try stroke(2)])
        #expect(contents([try stroke(1)], grouped: []).changedStrokes(since: old) == nil)
        #expect(contents([try stroke(1)], grouped: [try stroke(2, x: 50)]).changedStrokes(since: old) == nil)
        #expect(contents([try stroke(1)], grouped: [try stroke(2)], frame: 200).changedStrokes(since: old) == nil)
    }
}
