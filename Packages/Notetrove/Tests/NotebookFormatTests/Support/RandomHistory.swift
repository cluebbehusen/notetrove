import NotebookFormat
import TestSupport

/// Devices that write, erase, add, delete, move, and resize pages, add tags, and merge at random moments.
struct RandomHistory {
    typealias Merge = (Notebook, Notebook) throws -> Notebook

    private(set) var devices: [Notebook]
    private(set) var written: Set<StrokeID> = []
    private(set) var discarded: Set<StrokeID> = []
    private let merges: [Merge]
    private var random: SeededGenerator
    private var nextNumber = 1

    /// `merges` is how each device merges, and also says how many devices there are.
    init(seed: UInt64, merges: [Merge]) throws {
        random = SeededGenerator(seed: seed)
        self.merges = merges
        devices = Array(repeating: notebook(1, 2, 3), count: merges.count)
        for _ in 0..<Int.random(in: 5...30, using: &random) {
            try act()
        }
    }

    var lost: Set<StrokeID> {
        written.subtracting(discarded).subtracting(devices[0].strokeIDs)
    }

    /// Exchanges versions until nothing changes. Returns whether all devices agree.
    mutating func settle() throws -> Bool {
        for _ in 0..<12 {
            let before = devices
            try exchange()
            if devices == before {
                return Set(devices).count == 1
            }
        }
        return false
    }

    /// Every device merges what the others had at the same moment, as with a sync service. Merging one after the other
    /// would hide disagreements, because the second device would take over the result of the first.
    private mutating func exchange() throws {
        let before = devices
        for index in devices.indices {
            for other in before.indices where other != index {
                devices[index] = try merges[index](devices[index], before[other])
            }
        }
    }

    private mutating func act() throws {
        let device = devices.indices.randomElement(using: &random) ?? 0
        switch Int.random(in: 0..<14, using: &random) {
        case 0..<5: write(device)
        case 5..<7: try merge(device)
        case 7: erase(device)
        case 8: add(device)
        case 9: delete(device)
        case 10: move(device)
        case 11: resize(device)
        case 12: tag(device)
        default: try exchange()
        }
    }

    private mutating func write(_ device: Int) {
        guard let page = anyPage(device) else { return }
        let x = Int.random(in: 0..<12, using: &random) * 40
        let y = Int.random(in: 0..<16, using: &random) * 40
        devices[device].write(stroke(nextNumber, x: x, y: y), on: page, by: id(device))
        written.insert(StrokeID(value: UInt32(nextNumber)))
        nextNumber += 1
    }

    private mutating func erase(_ device: Int) {
        guard let page = anyPage(device),
            let stroke = devices[device].pages[page]?.strokes.randomElement(using: &random)?.strokeID
        else { return }
        devices[device].edit(page, by: id(device)) { page in
            page.strokes.removeAll { $0.strokeID == stroke }
            page.erasedStrokes.insert(stroke)
        }
        discarded.insert(stroke)
    }

    private mutating func add(_ device: Int) {
        let new = page(id: PageID(uuid: .random(using: &random)), clock: VersionVector().advanced(by: id(device)))
        devices[device].pages[new.id] = new
        devices[device].editPageList(by: id(device)) { $0.pages.insert(new.id, at: 0) }
    }

    private mutating func delete(_ device: Int) {
        guard let page = anyPage(device) else { return }
        discarded.formUnion(devices[device].pages[page]?.strokes.compactMap(\.strokeID) ?? [])
        devices[device].deletePage(page, by: id(device), at: "2026-12-26T12:00:00Z")
    }

    private mutating func move(_ device: Int) {
        guard let page = anyPage(device) else { return }
        devices[device].editPageList(by: id(device)) { list in
            list.pages.removeAll { $0 == page }
            list.pages.insert(page, at: Int.random(in: 0...list.pages.count, using: &random))
        }
    }

    /// A change that can't be combined with anything.
    private mutating func resize(_ device: Int) {
        guard let page = anyPage(device) else { return }
        let width = Double(Int.random(in: 500...700, using: &random))
        devices[device].edit(page, by: id(device)) { $0.setSize(width: width, height: 800) }
    }

    private mutating func tag(_ device: Int) {
        let tag = ["x", "y", "z"].randomElement(using: &random) ?? ""
        devices[device].editPageList(by: id(device)) { $0.tags.append(tag) }
    }

    private mutating func merge(_ device: Int) throws {
        let others = devices.indices.filter { $0 != device }
        guard let other = others.randomElement(using: &random) else { return }
        devices[device] = try merges[device](devices[device], devices[other])
    }

    private mutating func anyPage(_ device: Int) -> PageID? {
        devices[device].pages.keys.sorted().randomElement(using: &random)
    }

    private func id(_ device: Int) -> DeviceID {
        DeviceID(value: 0xAAAA_AAAA + UInt32(device))
    }
}
