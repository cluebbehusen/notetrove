import TestSupport
import Testing

@testable import NotebookFormat

private let left = stroke(10, x: 100, y: 100)
private let right = stroke(11, x: 300, y: 100)

@Suite struct CombiningTests {
    private func combine(_ one: Page, _ two: Page) -> Page? {
        let result = StrokeCombiner.combine(one, two)
        #expect((result == nil) == (StrokeCombiner.combine(two, one) == nil))
        return result
    }

    private func page(items: [JSONValue]) -> Page {
        Page(id: .numbered(1), width: 600, height: 800, items: items)
    }

    private func ids(_ page: Page?) -> [UInt32]? {
        page?.strokes.compactMap { $0.strokeID?.value }
    }

    @Test func insertsStrokesAfterTheOneTheyFollowed() {
        let (one, two) = (stroke(1, x: 0, y: 0), stroke(2, x: 0, y: 200))
        #expect(
            ids(combine(TestSupport.page(one, two, left), TestSupport.page(one, right, two))) == [
                1, 11, 2, 10,
            ]
        )
        #expect(ids(combine(TestSupport.page(one), TestSupport.page(right, one))) == [11, 1])
    }

    @Test(arguments: [(126, false), (127, false), (128, true)])
    func newStrokesMustBeSixPointsApart(x: Int, isPossible: Bool) {
        let (one, two) = (TestSupport.page(left), TestSupport.page(stroke(2, x: x, y: 100)))
        #expect((combine(one, two) != nil) == isPossible)
        let (below, above) = (TestSupport.page(left), TestSupport.page(stroke(2, x: 100, y: x)))
        #expect((combine(below, above) != nil) == isPossible)
    }

    @Test func theGapIsMeasuredWithoutRounding() {
        let one = stroke(1, x: 0, y: 0, changes: ["n": 1, "x": 3, "y": 0])
        let two = stroke(2, x: 0, y: 0, changes: ["n": 1, "x": 803, "y": 0])
        #expect(combine(TestSupport.page(one), TestSupport.page(two)) != nil)
    }

    @Test func aNewStrokeCannotShareItsIDWithAnotherLayer() {
        let other = inkLayer([left], id: "dddddddd-0000-4000-8000-000000000002")
        #expect(combine(page(items: [inkLayer([left]), other]), page(items: [inkLayer([]), other])) == nil)
    }

    @Test(arguments: [true, ["wrong"], [1]] as [JSONValue])
    func refusesADamagedListOfErasedStrokes(erased: JSONValue) throws {
        var fields = TestSupport.page(right).fields
        fields["erased"] = erased
        #expect(combine(TestSupport.page(left), try Page(.object(fields))) == nil)
    }

    /// Two people write on the same canvas, far from its origin.
    @Test func combinesACanvas() throws {
        func canvas(_ strokes: JSONValue...) -> Page {
            Page(canvas: .numbered(1), items: [inkLayer(strokes)])
        }
        let far = stroke(2, x: -5000, y: -8000)
        let combined = try #require(combine(canvas(left), canvas(far)))
        #expect(combined.isCanvas && ids(combined).map(Set.init) == [2, 10])
        #expect(combine(canvas(left), TestSupport.page(right)) == nil)
    }

    @Test func leavesUnknownItemsAlone() throws {
        let unknown: JSONValue = ["type": "future", "strokes": [["id": "00000007"]]]
        var (one, two) = (page(items: [inkLayer([left]), unknown]), page(items: [inkLayer([right]), unknown]))
        one.erasedStrokes = [StrokeID(value: 7)]
        two.erasedStrokes = [StrokeID(value: 7)]
        #expect(combine(one, two)?.erasedStrokes == [StrokeID(value: 7)])
    }

    @Test func respectsTransforms() {
        let moved = stroke(2, x: 0, y: 0, changes: ["transform": [1, 0, 0, 1, 100, 100]])
        #expect(combine(TestSupport.page(left), TestSupport.page(moved)) == nil)
        let turned = stroke(2, x: 100, y: 100, changes: ["transform": [0, 1, -1, 0, 0, 0]])
        #expect(combine(TestSupport.page(left), TestSupport.page(turned)) != nil)
    }

    @Test func remembersErasedStrokes() {
        var (one, two) = (TestSupport.page(left), TestSupport.page(right))
        one.erasedStrokes = [StrokeID(value: 7)]
        #expect(combine(one, two)?.erasedStrokes == [StrokeID(value: 7)])
        two.erasedStrokes = [StrokeID(value: 10)]
        #expect(combine(one, two) == nil)
    }

    @Test func combinesSeveralLayersAndKeepsOtherItems() throws {
        let empty: JSONValue = ["type": "ink"]
        let layer = "dddddddd-0000-4000-8000-000000000002"
        let one = page(items: [inkLayer([left]), empty, inkLayer([], id: layer)])
        let two = page(items: [inkLayer([]), empty, inkLayer([right], id: layer)])
        #expect(combine(one, two)?.items == [inkLayer([left]), empty, inkLayer([right], id: layer)])
    }

    @Test(
        arguments: [
            ("different items", [["type": "text", "text": "a"]], [["type": "text", "text": "b"]]),
            ("different kinds", [inkLayer([left])], [["type": "text"]]),
            ("a value that isn't an item", [inkLayer([left])], [7]),
            ("another number of items", [inkLayer([left])], [inkLayer([right]), inkLayer([])]),
            ("different layers", [inkLayer([left])], [inkLayer([right], id: "dddddddd-0000-4000-8000-000000000002")]),
            ("a changed stroke", [inkLayer([left])], [inkLayer([stroke(10, x: 100, y: 100, changes: ["w": 3000])])]),
            ("an id used twice", [inkLayer([left, left])], [inkLayer([right])]),
            ("a stroke without an id", [inkLayer([["n": 1]])], [inkLayer([right])]),
            ("a stroke that isn't an object", [inkLayer([1])], [inkLayer([right])]),
            ("a layer without strokes", [["type": "ink"]], [["type": "ink", "strokes": JSONValue([right])]]),
            (
                "the same stroke in two layers",
                [inkLayer([left]), inkLayer([], id: "2")], [inkLayer([]), inkLayer([left], id: "2")]
            ),
        ] as [(String, [JSONValue], [JSONValue])]
    )
    func refusesOtherDifferences(name: String, one: [JSONValue], two: [JSONValue]) {
        #expect(combine(page(items: one), page(items: two)) == nil)
    }

    @Test func refusesDifferentSettings() throws {
        var fields = TestSupport.page(right).fields
        fields["paper"] = "grid"
        #expect(combine(TestSupport.page(left), try Page(.object(fields))) == nil)
    }

    /// The place of a damaged stroke is unknown, so it may overlap.
    @Test(
        arguments: [
            ["n": 3], ["n": 0], ["n": "2"], ["x": nil], ["y": 0.5], ["w": [1, 2, 3]], ["w": nil], ["h": "wide"],
            ["x": [99_999_999, 2]], ["x": [9_007_199_254_740_991, 9_007_199_254_740_991]], ["w": -2_000_000_000],
            ["transform": [1, 0]], ["transform": 1], ["transform": [1, 0, 0, 1, 0, "0"]],
        ] as [JSONValue]
    )
    func refusesDamagedStrokes(changes: JSONValue) throws {
        var damaged = try #require(stroke(2, x: 300, y: 300).object)
        let changes = try #require(changes.object)
        for key in changes.keys {
            damaged[key] = changes[key] == .null ? nil : changes[key]
        }
        #expect(combine(TestSupport.page(left), TestSupport.page(.object(damaged))) == nil)
    }
}
