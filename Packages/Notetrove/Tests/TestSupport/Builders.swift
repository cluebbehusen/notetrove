public import NotebookFormat

/// A straight pen stroke, 2 points wide, that goes 20 points to the right and down.
public func stroke(_ number: Int, x: Int, y: Int, changes: JSONObject = [:]) -> JSONValue {
    var stroke: JSONObject = [
        "id": .string(StrokeID(value: UInt32(number)).description), "ink": "pen", "color": "#000000FF", "n": 2,
        "x": .integers([x * 100, 2000]), "y": .integers([y * 100, 2000]), "w": 2000,
    ]
    for key in changes.keys {
        stroke[key] = changes[key]
    }
    return .object(stroke)
}

public func inkLayer(_ strokes: [JSONValue], id: String = "dddddddd-0000-4000-8000-000000000001") -> JSONValue {
    ["type": "ink", "id": .string(id), "strokes": JSONValue(strokes)]
}

public func page(_ strokes: JSONValue..., id: PageID = .numbered(1), clock: VersionVector = VersionVector()) -> Page {
    var page = Page(id: id, width: 600, height: 800, items: [inkLayer(strokes)])
    page.clock = clock
    return page
}

public func notebook(_ numbers: Int...) -> Notebook {
    let ids = numbers.map(PageID.numbered)
    guard let id = NotebookID("cccccccc-0000-4000-8000-000000000001") else { preconditionFailure("invalid id") }
    let pages = ids.map { ($0, page(id: $0)) }
    return Notebook(pageList: PageList(id: id, pages: ids), pages: Dictionary(uniqueKeysWithValues: pages))
}

extension Page {
    public var strokes: [JSONValue] {
        get { items.first?.object?["strokes"]?.elements ?? [] }
        set { items[0] = inkLayer(newValue) }
    }
}

extension JSONValue {
    public var strokeID: StrokeID? {
        object?["id"]?.string.flatMap(StrokeID.init)
    }
}

extension Notebook {
    public var strokeIDs: Set<StrokeID> {
        Set(pages.values.flatMap { $0.strokes.compactMap(\.strokeID) })
    }

    /// Changes a page as the given device.
    public mutating func edit(_ id: PageID, by device: DeviceID, _ change: (inout Page) -> Void) {
        guard var page = pages[id] else { return }
        page.clock = nextClock(of: page, editedBy: device)
        change(&page)
        pages[id] = page
    }

    public mutating func write(_ stroke: JSONValue, on id: PageID, by device: DeviceID) {
        edit(id, by: device) { $0.strokes.append(stroke) }
    }

    public mutating func editPageList(by device: DeviceID, _ change: (inout PageList) -> Void) {
        pageList.clock = pageList.clock.advanced(by: device)
        change(&pageList)
    }
}
