/// The deletion marks of two page lists.
struct Deletions {
    let marks: [PageID: PageList.Deletion]
    /// Pages that are listed together with their latest mark. Someone has brought them back since, even if the newer
    /// version hasn't arrived.
    private let recovered: Set<PageID>

    init(_ first: PageList, _ second: PageList) {
        let marks = first.deletions.merging(second.deletions) { $0.joined(with: $1) }
        self.marks = marks
        recovered = Set(
            [first, second].flatMap { list in
                list.pages.filter { page in
                    list.deletions[page].map { $0.clock == marks[page]?.clock } ?? false
                }
            }
        )
    }

    func apply(to page: PageHeader) -> Bool {
        guard let mark = marks[page.id], !recovered.contains(page.id) else { return false }
        return switch page.clock.compared(to: mark.clock) {
        case .same, .older: true
        case .newer, .conflicting: false
        }
    }

    /// Whether a listed page that isn't on this device was deleted.
    func apply(toMissing page: PageID) -> Bool {
        marks[page] != nil && !recovered.contains(page)
    }
}
