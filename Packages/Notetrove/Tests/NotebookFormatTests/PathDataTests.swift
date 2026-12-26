import NotebookFormat
import TestSupport
import Testing

@Suite struct PathDataTests {
    @Test func readsEveryCommand() throws {
        let path = try #require(PathData(" M0 0 L 10,-5.25\nQ1 2 , 3 4C1 2 3 4 5 6 Z "))
        #expect(
            path.elements == [
                .move(PagePoint(x: 0, y: 0)), .line(PagePoint(x: 10, y: -5.25)),
                .quadratic(PagePoint(x: 1, y: 2), PagePoint(x: 3, y: 4)),
                .cubic(PagePoint(x: 1, y: 2), PagePoint(x: 3, y: 4), PagePoint(x: 5, y: 6)), .close,
            ]
        )
        #expect(path.text == "M0 0L10 -5.25Q1 2 3 4C1 2 3 4 5 6Z")
        #expect(PathData(path.text) == path)
    }

    @Test func roundsToThreeDecimals() {
        #expect(PathData([.move(PagePoint(x: 1.0 / 3, y: -0.0001))]).text == "M0.333 0")
    }

    @Test(arguments: [
        "", " ", "L0 0", "Z", "M", "M0", "M0 0 1 1", "M0 0 L1", "M0 0 Q1 1 2", "M0 0 l1 1", "M0 0 H5", "M0 0<script>",
        "M1e3 0", "M.5 0", "M5. 0", "M-.5 0", "M- 0", "M0-5", "M0 0 L2000000 0", "M0 0 é",
    ])
    func rejectsEverythingElse(text: String) {
        #expect(PathData(text) == nil)
    }
}
