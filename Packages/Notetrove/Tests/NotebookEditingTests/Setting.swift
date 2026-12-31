import Foundation
import NotebookFormat
import NotebookGeometry
import NotebookStore
import Testing

@testable import NotebookEditing

/// A folder with a library, and the private copies of two devices.
@MainActor
final class Setting {
    static let place = NotebookReference(title: "Notes")
    let folder = FileManager.default.temporaryDirectory.appending(path: "NotebookEditingTests-\(UUID().uuidString)")
    let location: FolderLocation

    init() throws {
        let root = folder.appending(path: "Library")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        location = FolderLocation(root)
    }

    deinit {
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            print("could not remove \(folder.path): \(error)")
        }
    }

    func library(_ device: String) -> Library {
        Library(location, privateCopies: folder.appending(path: device))
    }

    /// Creates the notebook if it doesn't exist yet, and opens it.
    func session(_ device: String = "one", timing: NotebookSession.Timing = .slow) async throws -> NotebookSession {
        let library = library(device)
        let new = Notebook.new(size: .letter, pattern: .ruled, by: DeviceID(value: 1))
        let exists = await location.exists(Self.place)
        let notebook = try await exists ? library.openNotebook(Self.place) : library.create(new, as: Self.place)
        let session = await NotebookSession(notebook, in: library, timing: timing)
        for page in session.pageList.pages {
            await session.load(page)
        }
        return session
    }
}

extension NotebookSession.Timing {
    /// Never saves or exchanges by itself during a test.
    static var slow: Self {
        var timing = Self()
        timing.pause = .seconds(1000)
        timing.longestWait = .seconds(1000)
        timing.exchangeInterval = .seconds(1000)
        return timing
    }
}

func stroke(_ number: UInt32, x: Double = 100, y: Double = 100) throws -> Stroke {
    let points = [StrokePoint(x: x, y: y, width: 2), StrokePoint(x: x + 20, y: y + 20, width: 2)]
    return try #require(Stroke(id: StrokeID(value: number), ink: .pen, color: .black, points: points))
}

extension NotebookSession {
    func notes(on page: PageID? = nil) throws -> InkLayer {
        let id = try page ?? #require(pageList.pages.first)
        return try #require(pages[id]?.loaded?.layer(forHighlights: false))
    }

    func write(_ stroke: Stroke, on page: PageID? = nil) throws {
        let id = try page ?? #require(pageList.pages.first)
        #expect(perform(.ink(id, [.adding(stroke, to: try notes(on: id))])))
    }

    func ids(on page: PageID? = nil) throws -> [UInt32] {
        try notes(on: page).strokes.map(\.id.value)
    }
}

func shape(
    _ kind: PageShape.Kind = .rectangle(radius: 0),
    x: Double,
    y: Double,
    width: Double,
    height: Double
) -> PageShape {
    PageShape(
        kind: kind,
        frame: PageRect(x: x, y: y, width: width, height: height),
        stroke: LineStyle(color: .black, width: 2)
    )
}

extension NotebookSession {
    @discardableResult
    func add(_ shapes: [PageShape], to page: PageID) -> Bool {
        guard let loaded = pages[page]?.loaded else { return false }
        return perform(.contents([page: [.items(.adding(shapes.map { .object($0.fields) }, to: loaded))]]))
    }

    @discardableResult
    func add(_ items: [PageItem], to page: PageID) -> Bool {
        guard let loaded = pages[page]?.loaded else { return false }
        return perform(.contents([page: [.items(.adding(items.compactMap(\.fields), to: loaded))]]))
    }

    func shapes(on page: PageID) -> [PageShape] {
        pages[page]?.loaded?.editableShapes ?? []
    }
}

/// A line from the right side of one shape to the left side of another.
func connect(_ first: PageShape, _ second: PageShape, route: PageConnector.Route = .straight) -> PageConnector {
    var connector = PageConnector(
        from: PagePoint(x: 0, y: 0),
        to: PagePoint(x: 1, y: 1),
        stroke: LineStyle(color: .black, width: 2)
    )
    connector.from = .attached(first.id, at: PagePoint(x: 1, y: 0.5))
    connector.to = .attached(second.id, at: PagePoint(x: 0, y: 0.5))
    connector.route = route
    return connector.routed(among: [first.id: first, second.id: second])
}
