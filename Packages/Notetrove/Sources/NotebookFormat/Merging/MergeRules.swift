/// What pages and page lists have in common when they are merged.
protocol Mergeable {
    var clock: VersionVector { get }
    var mergeRules: Int { get }
}

extension Page: Mergeable {}
extension PageList: Mergeable {}

enum MergeRules {
    /// The version of section 10 that this app follows.
    static let current = 1

    /// The version that settles conflicts between documents with equal clocks.
    ///
    /// With equal clocks no version can be told from the result it was settled into. Devices would go on exchanging them
    /// if they didn't all follow the same rules and keep the higher number.
    private static let forEqualClocks = 1

    /// The version that settles a conflict, and the number to store in the result.
    static func settling(_ first: some Mergeable, _ second: some Mergeable, own rules: Int) -> (rules: Int, mark: Int) {
        guard first.clock == second.clock else { return (rules, rules) }
        return (forEqualClocks, max(forEqualClocks, first.mergeRules, second.mergeRules))
    }

    /// The version to keep, or `nil` if the two conflict.
    ///
    /// Devices with different versions of the app can settle the same conflict differently. Their results then have
    /// equal clocks, and the one made by the newer rules is kept.
    static func newer<Document: Mergeable>(of first: Document, _ second: Document) -> Document? {
        switch first.clock.compared(to: second.clock) {
        case .newer: return first
        case .older: return second
        case .conflicting: return nil
        case .same:
            guard first.mergeRules != second.mergeRules else { return nil }
            return first.mergeRules > second.mergeRules ? first : second
        }
    }
}
