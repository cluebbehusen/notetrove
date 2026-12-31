import NotebookFormat
import TestSupport
import Testing

@Suite struct GroupTests {
    private let ellipse: JSONValue = [
        "type": "shape", "id": "eeeeeeee-0000-4000-8000-000000000001", "kind": "ellipse", "frame": [0, 0, 9, 9],
        "future": 1,
    ]
    private let ink: JSONValue = [
        "type": "ink", "id": "eeeeeeee-0000-4000-8000-000000000002", "name": "Notes",
        "strokes": [stroke(1, x: 0, y: 0), stroke(2, x: 0, y: 0)],
    ]
    private let unknown: JSONValue = ["type": "future", "id": "eeeeeeee-0000-4000-8000-000000000003", "a": 1]

    private func group(_ members: JSONValue...) throws -> PageGroup {
        let item = try #require(PageItem(PageGroup.json(id: .numbered(9), members: members)))
        guard case .group(let group) = item else { throw NotAGroup() }
        return group
    }

    private struct NotAGroup: Error {}

    @Test func membersKeepWhatIsNotKnown() throws {
        let inner = PageGroup.json(id: .numbered(4), members: [ellipse])
        let line = PageConnector(
            id: .numbered(5),
            from: PagePoint(x: 0, y: 0),
            to: PagePoint(x: 9, y: 9),
            stroke: LineStyle(color: .black, width: 1)
        )
        // The same shape twice would be damage.
        var other = ellipse.object ?? [:]
        other["id"] = "eeeeeeee-0000-4000-8000-000000000006"
        let group = try group(.object(other), ink, unknown, inner, .object(line.fields))
        #expect(group.items.flatMap(\.nested).map(\.id) == [6, 2, 3, 4, 1, 5].map(ItemID.numbered))
        #expect(group.items.flatMap(\.nested).compactMap(\.shape).map(\.id) == [6, 1].map(ItemID.numbered))
        #expect(group.items.compactMap(\.connector) == [line])
        let changed = group.map { item in
            switch item {
            case .shape(let shape): .shape(shape.copy(as: .numbered(7)))
            case .connector(let line): .connector(line.copy(as: ItemID()))
            case .ink(let layer): .ink(layer.copy(as: .numbered(8), strokes: Array(layer.strokes.prefix(1))))
            case .group(let inner): .group(inner.copy(as: ItemID()))
            case .other: item
            }
        }
        #expect(PageItem(.object(changed.fields)) == .group(changed))
        #expect(changed.members[0].object?["future"] == 1 && changed.members[1].object?["name"] == "Notes")
        #expect(changed.members[1].object?["strokes"]?.elements?.count == 1)
        #expect(changed.members[2] == unknown && changed.members.count == 5)
        #expect(group.map { $0 } == group)
        let turned = group.ordered([4, 3, 2, 1, 0])
        #expect(
            turned.items.map(\.id) == group.items.map(\.id).reversed() && turned.members == group.members.reversed()
        )
        #expect(PageItem(.object(turned.fields)) == .group(turned) && group.ordered([0, 1, 2, 3, 4]) == group)
    }

    @Test func canBeLocked() throws {
        var group = try group(ellipse)
        #expect(!group.isLocked)
        group.isLocked = true
        #expect(group.isLocked && PageItem(.object(group.fields)) == .group(group))
        let ink = try self.group(ink).map { item in
            if case .ink(let layer) = item { .ink(layer.locked(true)) } else { item }
        }
        #expect(ink.members[0].object?["locked"] == true && PageItem(.object(ink.fields)) == .group(ink))
        var line = PageConnector(
            from: PagePoint(x: 0, y: 0),
            to: PagePoint(x: 9, y: 9),
            stroke: LineStyle(color: .black, width: 1)
        )
        line.isLocked = true
        #expect(line.isLocked && line.fields["locked"] == true)
        line.isLocked = false
        group.isLocked = false
        #expect(line.fields["locked"] == nil && group.fields["locked"] == nil)
        guard case .shape(var shape) = group.items[0] else { return }
        shape.isLocked = true
        #expect(shape.fields["locked"] == true)
        shape.isLocked = false
        #expect(shape.fields["locked"] == nil)
    }
}
