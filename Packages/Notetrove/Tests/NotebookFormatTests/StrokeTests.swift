import Foundation
import TestSupport
import Testing

@testable import NotebookFormat

@Suite struct StrokeTests {
    private let id = StrokeID(value: 7)

    private func stroke(_ points: StrokePoint...) throws -> Stroke {
        try #require(Stroke(id: id, ink: .pen, color: .black, points: points))
    }

    @Test func leavesOutWhatIsUsual() throws {
        let stroke = try stroke(StrokePoint(x: 1, y: 2, width: 3), StrokePoint(x: 1.5, y: 2, width: 3))
        #expect(
            stroke.fields == [
                "id": "00000007", "ink": "pen", "color": "#000000FF", "n": 2, "x": [100, 50], "y": 200, "w": 3000,
            ]
        )
    }

    @Test func pointsSurviveWritingAndReading() throws {
        let points = (0..<5).map { index in
            let value = Double(index) / 10
            return StrokePoint(
                x: 10 + value,
                y: 20 - value,
                width: 2 + value,
                height: 1 + value,
                angle: value,
                time: value,
                force: 1 - value,
                altitude: 1 + value,
                opacity: 1 - value,
                spread: 1 + value,
                threshold: value,
                jitter: value
            )
        }
        let stroke = try #require(Stroke(id: id, ink: .fountain, color: .white, points: points))
        let copy = try Stroke(.object(stroke.fields))
        #expect(copy == stroke)
        #expect(copy.ink == .fountain)
        #expect(copy.color == .white)
        #expect(copy.points == points)
    }

    @Test func theDurationGivesEvenTimes() throws {
        var stroke = try stroke(
            StrokePoint(x: 0, y: 0, width: 1),
            StrokePoint(x: 1, y: 0, width: 1),
            StrokePoint(x: 2, y: 0, width: 1)
        )
        stroke.duration = 500
        #expect(stroke.points.map(\.time) == [0, 0.25, 0.5])
        #expect(stroke.points[1].height == 1)
    }

    @Test func aSinglePointHasNoDuration() throws {
        var stroke = try stroke(StrokePoint(x: 0, y: 0, width: 1))
        stroke.duration = 500
        #expect(stroke.points.map(\.time) == [0])
    }

    @Test func rejectsPointsThatCannotBeStored() {
        #expect(Stroke(id: id, ink: .pen, color: .black, points: []) == nil)
        let bad: [StrokePoint] = [
            StrokePoint(x: .nan, y: 0, width: 1), StrokePoint(x: 0, y: .infinity, width: 1),
            StrokePoint(x: 2_000_000, y: 0, width: 1),
        ]
        for point in bad {
            #expect(Stroke(id: id, ink: .pen, color: .black, points: [point]) == nil)
        }
        let many = Array(repeating: StrokePoint(x: 0, y: 0, width: 1), count: StrokeChannel.mostPoints + 1)
        #expect(Stroke(id: id, ink: .pen, color: .black, points: many) == nil)
    }

    @Test func changesAreStoredAndKeepUnknownFields() throws {
        var fields = try stroke(StrokePoint(x: 0, y: 0, width: 1)).fields
        fields["future"] = 1
        var stroke = try Stroke(.object(fields))
        stroke.color = .white
        stroke.transform = PageTransform(a: 1, b: 0, c: 0, d: 1, e: 1.0 / 3, f: 0)
        stroke.mask = StrokeMask(path: try #require(PathData("M0 0L1 1Z")), usesEvenOddRule: true)
        #expect(stroke.fields["mask"] == ["d": "M0 0L1 1Z", "rule": "evenodd"])
        stroke.mask?.usesEvenOddRule = false
        #expect(stroke.fields["mask"] == ["d": "M0 0L1 1Z", "rule": "nonzero"])
        stroke.start = 1_790_000_000_000
        stroke.duration = 20
        stroke.seed = 5
        stroke.wetGroup = UUID(uuidString: "0F8FAD5B-D9CB-469F-A165-70867728950E")
        #expect(stroke.fields["future"] == 1)
        #expect(stroke.fields["transform"] == [1, 0, 0, 1, 0.333333, 0])
        #expect(stroke.fields["wet"] == "0f8fad5b-d9cb-469f-a165-70867728950e")

        let copy = try Stroke(.object(stroke.fields))
        #expect(copy.color == .white)
        #expect(copy.mask == stroke.mask)
        #expect(copy.start == 1_790_000_000_000)
        #expect(copy.duration == 20)
        #expect(copy.seed == 5)
        #expect(copy.wetGroup == stroke.wetGroup)

        stroke.transform = .identity
        stroke.mask = nil
        stroke.start = nil
        stroke.duration = nil
        stroke.seed = nil
        stroke.wetGroup = nil
        #expect(stroke.fields.keys == ["id", "ink", "color", "n", "x", "y", "w", "future"])
    }

    @Test func movingKeepsTheOtherNumbersOfTheTransform() throws {
        var fields = try stroke(StrokePoint(x: 0, y: 0, width: 1)).fields
        fields["transform"] = [0.123456789, 0, 0, 1, 1, 0]
        var stroke = try Stroke(.object(fields))
        stroke.transform.e += 1.0 / 3
        #expect(stroke.fields["transform"] == [0.123456789, 0, 0, 1, 1.333333, 0])
    }

    @Test func changesRemoveExtensionsOfOtherSoftware() throws {
        var fields = try stroke(StrokePoint(x: 0, y: 0, width: 1)).fields
        fields["ext"] = ["com.apple.pencilkit": 1, "org.example": 2]
        var stroke = try Stroke(.object(fields))
        stroke.color = .white
        #expect(stroke.fields["ext"] == ["com.apple.pencilkit": 1])
        fields["ext"] = ["org.example": 2]
        stroke = try Stroke(.object(fields))
        stroke.color = .white
        #expect(stroke.fields["ext"] == nil)
    }

    @Test func aCopyDiffersOnlyInItsID() throws {
        let original = try stroke(StrokePoint(x: 0, y: 0, width: 1))
        let copy = original.copy(as: StrokeID(value: 8))
        #expect(copy.id == StrokeID(value: 8))
        #expect(copy.fields["id"] == "00000008")
        #expect(copy.copy(as: id) == original)
    }

    @Test func storesWhatOnlyPencilKitNeeds() throws {
        var stroke = try stroke(StrokePoint(x: 0, y: 0, width: 1))
        #expect(stroke.pencilKitExtension == nil)
        stroke.setPencilKitExtension(["sizeW": 5], renderState: "a")
        #expect(stroke.fields["ext"] == ["com.apple.pencilkit": ["sizeW": 5, "renderState": "a"]])
        #expect(stroke.pencilKitExtension == ["sizeW": 5, "renderState": "a"])
        stroke.setPencilKitExtension([:], renderState: nil)
        #expect(stroke.fields["ext"] == nil)
    }

    @Test func anUnknownInkLooksLikeAPen() throws {
        var fields = try stroke(StrokePoint(x: 0, y: 0, width: 1)).fields
        fields["ink"] = "charcoal"
        let stroke = try Stroke(.object(fields))
        #expect(stroke.ink == .pen)
        #expect(stroke.fields["ink"] == "charcoal")
        #expect(stroke.transform.applied(to: PagePoint(x: 1, y: 2)) == PagePoint(x: 1, y: 2))
    }

    @Test(
        arguments: [
            ("id", 1), ("ink", nil), ("color", "black"), ("x", nil), ("n", nil), ("w", "wide"), ("angle", [1, 2]),
            ("transform", [1, 0]), ("mask", ["d": "M0"]), ("mask", 1),
        ] as [(String, JSONValue)]
    )
    func reportsTheDamagedField(field: String, value: JSONValue) throws {
        var fields = try stroke(StrokePoint(x: 0, y: 0, width: 1)).fields
        fields[field] = value == .null ? nil : value
        let error = #expect(throws: DamageError.self) { try Stroke(.object(fields)) }
        #expect(error?.field == field)
    }

    /// Writing the points of a stroke again must not change them, or every edit would move the ink a little.
    @Test(arguments: FormatFolder.examples)
    func pointsOfTheExamplesAreWrittenAsTheyWere(example: String) throws {
        let folder = "examples/\(example).notetrove"
        let list = try DocumentFile.readPageList(FormatFolder.bytes("\(folder)/notebook.json"))
        for id in list.pages {
            let page = try DocumentFile.readPage(FormatFolder.bytes("\(folder)/pages/\(id).json.gz"))
            for case .ink(let layer) in page.contents.items {
                for stroke in layer.strokes {
                    let points = stroke.points
                    let copy = try #require(Stroke(id: stroke.id, ink: stroke.ink, color: stroke.color, points: points))
                    for channel in StrokeChannel.allCases where channel != .time {
                        try #require(
                            copy.points.map { $0[keyPath: channel.property] }
                                == points.map { $0[keyPath: channel.property] }
                        )
                        try #require(
                            channel.steps(of: copy.fields) == channel.steps(of: stroke.fields)
                                || copy.fields[channel.rawValue] == nil
                        )
                    }
                }
            }
        }
    }

    @Test func aTransformHasToFitIntoAFile() {
        let far = PageTransform(a: 1, b: 0, c: 0, d: 1, e: -1_000_000, f: 0)
        #expect(far.canBeStored)
        #expect(!PageTransform(a: 1, b: 0, c: 0, d: 1, e: 0, f: 1_000_000.1).canBeStored)
    }
}
