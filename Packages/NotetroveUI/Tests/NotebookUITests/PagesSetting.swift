import NotebookEditing
import NotebookFormat
import NotebookStore
import Testing
import UIKit

@testable import NotebookUI

/// Pages that are laid out as on the screen, with a library of their own.
@MainActor
final class PagesSetting {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "PagesTests-\(UUID().uuidString)")
    private let store: UserDefaults
    private let storeName = "PagesTests-\(UUID().uuidString)"

    init() throws {
        store = try #require(UserDefaults(suiteName: storeName))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: storeName)
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            print("could not remove \(folder.path): \(error)")
        }
    }

    /// A page of paper, and one in landscape below it, which is shown smaller.
    func pages() async throws -> PagesController {
        let session = try await session()
        let first = try #require(session.pageList.pages.first)
        // The most common width decides about the size of the others.
        session.addPage(after: first)
        session.addPage(after: first, size: PaperSize.letter.turned, pattern: .blank)
        return open(session)
    }

    /// A canvas after a page of paper, with a circle from 1000 to 1400 on it. It is open, or between the pages.
    func canvas(isOpen: Bool = true, width: Double = 400) async throws -> PagesController {
        let session = try await session()
        let first = try #require(session.pageList.pages.first)
        let canvas = try #require(session.addCanvas(after: first))
        let box = PageShape(
            kind: .ellipse,
            frame: PageRect(x: 1000, y: 1000, width: width, height: 400),
            stroke: LineStyle(color: .black, width: 2)
        )
        let loaded = try #require(session.pages[canvas]?.loaded)
        #expect(session.perform(.contents([canvas: [.items(.adding([.shape(box)], to: loaded))]])))
        return open(session, canvas: isOpen ? canvas : nil)
    }

    private func session() async throws -> NotebookSession {
        let root = folder.appending(path: "Library")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let library = Library(FolderLocation(root), privateCopies: folder.appending(path: "Private"))
        let new = Notebook.new(size: .letter, pattern: .blank, by: DeviceID(value: 1))
        let session = await NotebookSession(
            try await library.create(new, as: NotebookReference(title: "Notes")),
            in: library
        )
        await session.load(try #require(session.pageList.pages.first))
        return session
    }

    private func open(_ session: NotebookSession, canvas: PageID? = nil) -> PagesController {
        let pages = PagesController(
            session: session,
            tools: ToolModel(store),
            settings: AppSettings(store),
            editor: EditorState(),
            canvas: canvas
        )
        pages.view.frame = CGRect(x: 0, y: 0, width: 800, height: canvas == nil ? 2400 : 1000)
        pages.view.layoutIfNeeded()
        pages.updateProperties()
        return pages
    }

    @discardableResult
    func write(
        _ number: UInt32,
        x: Double = 100,
        y: Double,
        width: Double = 200,
        in pages: PagesController
    ) throws -> Stroke {
        let id = pages.session.pageList.pages[0]
        let points = [StrokePoint(x: x, y: y, width: 4), StrokePoint(x: x + width, y: y, width: 4)]
        let stroke = try #require(Stroke(id: StrokeID(value: number), ink: .pen, color: .black, points: points))
        let layer = try #require(pages.session.pages[id]?.loaded?.layer(forHighlights: false))
        #expect(pages.session.perform(.ink(id, [.adding(stroke, to: layer)])))
        return stroke
    }

    func strokes(on page: Int, in pages: PagesController) throws -> [Stroke] {
        let loaded = try #require(pages.session.pages[pages.session.pageList.pages[page]]?.loaded)
        return loaded.layers.flatMap(\.strokes)
    }

    /// A point of a page among all pages.
    func place(_ x: Double, _ y: Double, on page: Int = 0, in pages: PagesController) throws -> CGPoint {
        try #require(pages.place(of: pages.session.pageList.pages[page])).contentPoint(CGPoint(x: x, y: y))
    }

    func shapes(on page: Int = 0, in pages: PagesController) throws -> [PageShape] {
        let loaded = try #require(pages.session.pages[pages.session.pageList.pages[page]]?.loaded)
        return loaded.editableShapes
    }

    func connectors(in pages: PagesController) throws -> [PageConnector] {
        let loaded = try #require(pages.session.pages[pages.session.pageList.pages[0]]?.loaded)
        return loaded.editableItems.compactMap(\.connector)
    }

    func add(_ items: PageItem..., in pages: PagesController) throws {
        let id = pages.session.pageList.pages[0]
        let loaded = try #require(pages.session.pages[id]?.loaded)
        #expect(pages.session.perform(.contents([id: [.items(.adding(items, to: loaded))]])))
    }

    /// Selects or moves something with the lasso.
    func drag(_ places: (Double, Double)..., in pages: PagesController) throws {
        let points = try places.map { try place($0.0, $0.1, in: pages) }
        pages.lasso.pen(.began, Array(points.prefix(1)))
        for point in points.dropFirst() { pages.lasso.pen(.moved, [point]) }
        pages.lasso.pen(.ended, points.suffix(1))
    }

    /// Draws a line through these places and doesn't lift the pen.
    func sketch(_ corners: [(Double, Double)], in pages: PagesController) throws {
        let points = zip(corners, corners.dropFirst()).flatMap { start, end in
            (0...20).map { step in
                let part = Double(step) / 20
                return (start.0 + (end.0 - start.0) * part, start.1 + (end.1 - start.1) * part)
            }
        }
        let places = try points.map { try place($0.0, $0.1, in: pages) }
        pages.sketch.pen(.began, Array(places.prefix(1)))
        pages.sketch.pen(.moved, Array(places.dropFirst()))
    }

    @discardableResult
    func addBox(_ frame: PageRect, in pages: PagesController) throws -> PageShape {
        let id = pages.session.pageList.pages[0]
        let box = PageShape(kind: .rectangle(radius: 0), frame: frame, stroke: LineStyle(color: .black, width: 2))
        let loaded = try #require(pages.session.pages[id]?.loaded)
        #expect(pages.session.perform(.contents([id: [.items(.adding([.object(box.fields)], to: loaded))]])))
        return box
    }
}
