import TestSupport
import Testing

@testable import NotebookFormat

/// Random histories of two to four devices. In the end all devices have to agree, and no stroke may be missing that
/// nobody erased or deleted.
@Suite struct HistoryTests {
    private static let seeds: Range<UInt64> = 0..<150

    private static func merge(rules: Int) -> RandomHistory.Merge {
        { try $0.merged(with: $1, rules: rules).0 }
    }

    /// Whether any of the histories ends in a loss or a disagreement.
    private func findsMistake(in merges: [RandomHistory.Merge]) throws -> Bool {
        try Self.seeds.contains { seed in
            var history = try RandomHistory(seed: seed, merges: merges)
            return try !history.settle() || !history.lost.isEmpty
        }
    }

    @Test(arguments: [[1, 1], [1, 1, 1], [1, 1, 1, 1], [0, 1], [0, 1, 1], [0, 0, 1]])
    func nothingIsLostAndAllDevicesAgree(rules: [Int]) throws {
        #expect(try !findsMistake(in: rules.map(Self.merge)))
    }

    @Test func theOrderOfMergingMakesNoDifference() throws {
        for seed in Self.seeds {
            let devices = try RandomHistory(seed: seed, merges: [Self.merge(rules: 1), Self.merge(rules: 1)]).devices
            let forward = try devices[0].merged(with: devices[1])
            let backward = try devices[1].merged(with: devices[0])
            try #require(forward == backward)
        }
    }

    @Test func unchangedPagesDoNotHaveToBeLoaded() throws {
        for seed in Self.seeds {
            let devices = try RandomHistory(seed: seed, merges: [Self.merge(rules: 1), Self.merge(rules: 1)]).devices
            let unchanged = devices[0].pages.values.filter { devices[1].pages[$0.id] == $0 }
            var (first, second) = (devices[0], devices[1])
            for page in unchanged {
                first.pages[page.id] = nil
                second.pages[page.id] = nil
            }
            var (merged, notes) = try first.merged(with: second, unchanged: unchanged.map(PageHeader.init))
            for page in unchanged where merged.pageList.pages.contains(page.id) {
                merged.pages[page.id] = page
            }
            try #require(try devices[0].merged(with: devices[1]) == (merged, notes))
        }
    }

    // The tests above have to notice each of the following mistakes.

    @Test func droppingStrokesWhenCombiningIsNoticed() throws {
        let broken: RandomHistory.Merge = { first, second in
            var (merged, notes) = try first.merged(with: second)
            for case .combined(let page) in notes {
                guard let original = first.pages[page] ?? second.pages[page] else { continue }
                merged.pages[page]?.items = original.items
            }
            return merged
        }
        #expect(try findsMistake(in: [broken, broken]))
    }

    @Test func preferringTheOwnVersionIsNoticed() throws {
        let broken: RandomHistory.Merge = { first, second in
            var merged = try first.merged(with: second).0
            for (id, page) in first.pages {
                merged.pages[id]?.items = page.items
            }
            return merged
        }
        #expect(try findsMistake(in: [broken, broken]))
    }

    @Test func forgettingTheCopyIsNoticed() throws {
        let broken: RandomHistory.Merge = { first, second in
            var (merged, notes) = try first.merged(with: second)
            for case .keptBoth(_, let copy) in notes {
                merged.pages[copy] = nil
                merged.pageList.pages.removeAll { $0 == copy }
            }
            return merged
        }
        #expect(try findsMistake(in: [broken, broken]))
    }
}
