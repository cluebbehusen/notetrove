extension Array where Element: Hashable {
    /// This order, with the elements that only `other` has inserted after the element they follow there.
    func woven(with other: [Element]) -> [Element] {
        var result = self
        var present = Set(self)
        var previous: Element?
        for element in other {
            if present.insert(element).inserted {
                let position = previous.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                result.insert(element, at: position)
            }
            previous = element
        }
        return result
    }
}
