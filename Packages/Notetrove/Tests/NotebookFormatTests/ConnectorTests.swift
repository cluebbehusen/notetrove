import NotebookFormat
import TestSupport
import Testing

private struct NotAConnector: Error {}

@Suite struct ConnectorTests {
    private let first = ItemID.numbered(1)
    private let second = ItemID.numbered(2)
    private let style = LineStyle(color: .black, width: 2)

    private func read(_ fields: JSONObject) throws -> PageConnector {
        let item = try #require(PageItem(.object(fields)))
        guard case .connector(let connector) = item else { throw NotAConnector() }
        return connector
    }

    /// From the first item to a point, with a bend and a label.
    private func full() throws -> PageConnector {
        let label: JSONValue = [
            "paragraphs": [["runs": [["text": "HTTPS"]]]], "size": 10,
            "lines": [["p": 0, "from": 0, "to": 5, "x": 40, "baseline": 8, "width": 20]],
        ]
        return try read([
            "type": "connector", "id": .string(ItemID.numbered(9).description), "ext": ["other": 1], "future": 2,
            "from": ["item": .string(first.description), "at": [1, 0.5]], "to": ["point": [100, 0]],
            "path": "M0 0L50 20L100 0", "bends": [[50, 20]], "text": label,
            "stroke": ["color": "#000000FF", "width": 2, "future": 3],
        ])
    }

    @Test func aNewLineCanBeReadAgain() throws {
        var line = PageConnector(from: PagePoint(x: 1, y: 2), to: PagePoint(x: 30, y: 40), stroke: style, end: .arrow)
        #expect(line.path.text == "M1 2L30 40" && line.end == .arrow && line.start == .none && line.label == nil)
        #expect(try read(line.fields) == line)
        line.from = .attached(first, at: PagePoint(x: 1, y: 0.5))
        line.route = .orthogonal
        line.start = .circle
        line.end = .none
        line.stroke.dash = .dashed
        line.path = try #require(PathData("M5 5L30 5L30 40"))
        #expect(try read(line.fields) == line)
        #expect(line.fields["end"] == nil && line.from.item == first && line.to.item == nil)
    }

    @Test func keepsWhatItDoesNotKnow() throws {
        var line = try full()
        line.stroke.color = .white
        #expect(line.fields["future"] == 2 && line.fields["ext"] == nil)
        #expect(line.fields["stroke"]?.object?["future"] == 3)
    }

    /// What stays the same is written as it was, with everything that isn't known.
    @Test func anUnchangedEndKeepsItsFields() throws {
        var fields = try full().fields
        fields["from"] = ["item": .string(first.description), "at": [1, 0.123456], "future": 4]
        fields["path"] = "M0.12345 0L100 0"
        let line = try read(fields)
        let same = line.moved(by: .identity) { _ in true }
        #expect(same.fields["from"] == fields["from"] && same.fields["path"] == fields["path"])
        #expect(line.copy(as: .numbered(8), renaming: [first: second]).fields["from"]?.object?["at"] == [1, 0.123456])
    }

    @Test func movesWithEverythingOnIt() throws {
        let line = try full()
        let place = PageTransform(a: 2, b: 0, c: 0, d: 2, e: 10, f: 0)
        let moved = line.moved(by: place) { $0 == first }
        #expect(moved.from == line.from && moved.to == .free(PagePoint(x: 210, y: 0)))
        #expect(moved.path.text == "M10 0L110 40L210 0" && moved.bends == [PagePoint(x: 110, y: 40)])
        #expect(moved.stroke.width == 4 && moved.label?.size == 20)
        #expect(moved.label?.lines[0].x == 90 && moved.label?.lines[0].baseline == 16)
        #expect(try read(moved.fields) == moved)
        // The item stays behind.
        #expect(line.moved(by: place) { _ in false }.from == .free(PagePoint(x: 10, y: 0)))
    }

    @Test func letsGoOfWhatIsGone() throws {
        let line = try full()
        let free = line.released { $0 == first }
        #expect(free.from == .free(PagePoint(x: 0, y: 0)) && free.path == line.path && free.label == line.label)
        #expect(line.released { $0 == second }.from == line.from)
    }

    @Test func theLabelStaysNextToTheMiddle() throws {
        var line = try full()
        line.path = try #require(PathData("M0 0L300 40"))
        #expect(line.label?.lines[0].x == 140 && line.label?.lines[0].baseline == 28)
        #expect(try read(line.fields) == line)
    }

    @Test func aCopyIsAttachedToOtherItems() throws {
        let line = try full()
        let copy = line.copy(as: .numbered(8), renaming: [first: second])
        #expect(copy.id == .numbered(8) && copy.from == .attached(second, at: PagePoint(x: 1, y: 0.5)))
        #expect(copy.to == line.to)
        #expect(line.copy(as: .numbered(8)).from == line.from)
        #expect(try read(copy.fields) == copy)
    }
}
