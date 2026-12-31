/// Something with its place in a list.
public struct Placed<Element: Hashable & Sendable>: Hashable, Sendable {
    public let index: Int
    public let element: Element

    public init(index: Int, element: Element) {
        self.index = index
        self.element = element
    }
}

/// A change doesn't fit the page, because the page has been replaced since.
struct OutdatedChangeError: Error {}

extension Array where Element: Hashable & Sendable {
    /// The list after some elements have left it, and others have entered it. The places of the first are those from
    /// before, and the places of the others those from afterwards, both in ascending order.
    func replacing(_ removed: [Placed<Element>], with inserted: [Placed<Element>]) throws(OutdatedChangeError)
        -> [Element]
    {
        var elements = self
        for placed in removed.reversed() {
            guard elements.indices.contains(placed.index), elements[placed.index] == placed.element else {
                throw OutdatedChangeError()
            }
            elements.remove(at: placed.index)
        }
        for placed in inserted {
            guard placed.index <= elements.count else { throw OutdatedChangeError() }
            elements.insert(placed.element, at: placed.index)
        }
        return elements
    }

    /// Puts others in the place of some elements, or nothing where the list is empty. `nil` stays as it is.
    func places(replacing new: (Element) -> [Element]?) -> (removed: [Placed<Element>], inserted: [Placed<Element>]) {
        var removed: [Placed<Element>] = []
        var inserted: [Placed<Element>] = []
        var index = 0
        for (oldIndex, element) in enumerated() {
            guard let new = new(element) else {
                index += 1
                continue
            }
            removed.append(Placed(index: oldIndex, element: element))
            for element in new {
                inserted.append(Placed(index: index, element: element))
                index += 1
            }
        }
        return (removed, inserted)
    }
}
