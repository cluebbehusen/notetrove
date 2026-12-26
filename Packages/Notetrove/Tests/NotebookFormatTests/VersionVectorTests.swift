import TestSupport
import Testing

@testable import NotebookFormat

@Suite struct VersionVectorTests {
    @Test(arguments: [
        ([:], [:], VersionVector.Comparison.same),
        (["a": 2, "b": 1], ["a": 2, "b": 1], .same),
        (["a": 1], [:], .newer),
        (["a": 2, "b": 1], ["a": 1, "b": 1], .newer),
        ([:], ["a": 1], .older),
        (["a": 1], ["a": 1, "b": 3], .older),
        (["a": 1], ["b": 1], .conflicting),
        (["a": 2, "b": 1], ["a": 1, "b": 2], .conflicting),
    ])
    func comparesTwoVersions(left: [DeviceID: Int], right: [DeviceID: Int], expected: VersionVector.Comparison) {
        #expect(VersionVector(left).compared(to: VersionVector(right)) == expected)
    }

    @Test func treatsZeroLikeAnUnknownDevice() {
        #expect(VersionVector(["a": 0]) == VersionVector())
        #expect(VersionVector(["a": 0, "b": 1]).devices.sorted() == ["b"])
    }

    @Test func mergingKeepsTheHighestCounterOfEachDevice() {
        let merged = VersionVector(["a": 3, "b": 1]).merged(with: VersionVector(["b": 2, "c": 1]))
        #expect(merged == VersionVector(["a": 3, "b": 2, "c": 1]))
    }

    @Test func advancingMakesAVersionNewer() {
        let old = VersionVector(["a": 1, "b": 4])
        let new = old.advanced(by: "a")
        #expect(new["a"] == 2)
        #expect(new.compared(to: old) == .newer)
        #expect(VersionVector().advanced(by: "a")["a"] == 1)
    }

    @Test func advancingNeverReusesANumber() {
        let afterDeletion = VersionVector(["a": 1]).advanced(by: "a", above: VersionVector(["a": 5]))
        #expect(afterDeletion["a"] == 6)
    }

    @Test func theHighestCounterIsNotExceeded() {
        let highest = VersionVector(["a": VersionVector.largestCounter])
        #expect(highest.advanced(by: "a") == highest)
    }

    @Test func renamingKeepsTheHigherCounterIfNamesCoincide() {
        #expect(VersionVector(["a": 2, "b": 5]).renamingDevices { _ in "c" } == VersionVector(["c": 5]))
    }

    @Test func readsAndWritesJSON() {
        let json: JSONValue = ["aaaaaaaa": 1, "bbbbbbbb": 9_007_199_254_740_991]
        let clock = VersionVector(json)
        #expect(clock?["b"] == VersionVector.largestCounter)
        #expect(clock?.json == json)
    }

    @Test(
        arguments: [
            nil, [], ["a": 1], ["aaaaaaaa": -1], ["aaaaaaaa": 0.5], ["aaaaaaaa": "1"],
            ["aaaaaaaa": 9_007_199_254_740_992],
        ] as [JSONValue]
    )
    func rejectsInvalidJSON(json: JSONValue) {
        #expect(VersionVector(json) == nil)
    }
}
