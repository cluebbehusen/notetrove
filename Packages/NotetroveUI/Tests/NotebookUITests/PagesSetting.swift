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
        let root = folder.appending(path: "Library")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let library = Library(FolderLocation(root), privateCopies: folder.appending(path: "Private"))
        let new = Notebook.new(size: .letter, pattern: .blank, by: DeviceID(value: 1))
        let session = await NotebookSession(
            try await library.create(new, as: NotebookReference(title: "Notes")),
            in: library
        )
        let first = try #require(session.pageList.pages.first)
        await session.load(first)
        // The most common width decides about the size of the others.
        session.addPage(after: first)
        session.addPage(after: first, size: PaperSize.letter.turned, pattern: .blank)
        let pages = PagesController(
            session: session,
            tools: ToolModel(store),
            settings: AppSettings(store),
            editor: EditorState()
        )
        pages.view.frame = CGRect(x: 0, y: 0, width: 800, height: 2400)
        pages.view.layoutIfNeeded()
        pages.updateProperties()
        return pages
    }

    @discardableResult
    func write(_ number: UInt32, x: Double = 100, y: Double, in pages: PagesController) throws -> Stroke {
        let id = pages.session.pageList.pages[0]
        let points = [StrokePoint(x: x, y: y, width: 4), StrokePoint(x: x + 200, y: y, width: 4)]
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

    @discardableResult
    func addBox(_ frame: PageRect, in pages: PagesController) throws -> PageShape {
        let id = pages.session.pageList.pages[0]
        let box = PageShape(kind: .rectangle(radius: 0), frame: frame, stroke: LineStyle(color: .black, width: 2))
        let loaded = try #require(pages.session.pages[id]?.loaded)
        #expect(pages.session.perform(.contents([id: [.items(.adding([.object(box.fields)], to: loaded))]])))
        return box
    }
}
