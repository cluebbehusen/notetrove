import Foundation
import NotebookFormat
import NotebookStore
import Testing

@testable import NotebookEditing

/// Moving a selection from one page to another.
@MainActor
@Suite struct PageTransferTests {
    private let setting: Setting

    init() throws {
        setting = try Setting()
    }

    /// A notebook with two pages, and strokes on the first one.
    private func session(strokes: ClosedRange<UInt32> = 1...3) async throws -> (NotebookSession, PageID, PageID) {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        for number in strokes {
            try session.write(try stroke(number))
        }
        session.addPage(after: first)
        return (session, first, session.pageList.pages[1])
    }

    private func transfer(
        _ ids: Set<UInt32>,
        from source: PageID,
        to target: PageID,
        in session: NotebookSession
    ) throws -> PageTransfer {
        let pages = try [source, target].map { try #require(session.pages[$0]?.loaded) }
        return try #require(
            PageTransfer(
                of: PageSelection(strokes: Set(ids.map(StrokeID.init))),
                from: pages[0],
                to: pages[1],
                place: .identity
            )
        )
    }

    @Test func isOneStepOnBothPages() async throws {
        let (session, first, second) = try await session()
        let transfer = try transfer([1, 3], from: first, to: second, in: session)
        #expect(session.perform(transfer.change))
        #expect(try session.ids(on: first) == [2])
        #expect(try session.ids(on: second) == [1, 3])
        let moved = PageSelection(strokes: [StrokeID(value: 1), StrokeID(value: 3)])
        #expect(transfer.arrived(moved) == moved)

        #expect(await session.undo() == first)
        #expect(try session.ids(on: first) == [1, 2, 3])
        #expect(try session.ids(on: second).isEmpty)
        #expect(await session.redo() == second)
        #expect(try session.ids(on: second) == [1, 3])
    }

    /// Both pages can have been unloaded since.
    @Test func canBeUndoneFromFarAway() async throws {
        let (session, first, second) = try await session()
        #expect(session.perform(try transfer([1], from: first, to: second, in: session).change))
        await session.save()
        session.unloadPages(except: [])
        #expect(session.pages.isEmpty)
        await session.undo()
        #expect(try session.ids(on: first) == [1, 2, 3])
        #expect(try session.ids(on: second).isEmpty)
    }

    /// If one page can't be changed, the other stays as it is.
    @Test func changesBothPagesOrNone() async throws {
        let (session, first, second) = try await session()
        let outdated = try transfer([1, 2], from: first, to: second, in: session)
        try session.write(try stroke(9), on: second)
        let layer = try session.notes(on: first)
        let erased = try #require(InkChange.replacing([StrokeID(value: 1): []], in: layer))
        #expect(session.perform(.ink(first, [erased])))
        #expect(!session.perform(outdated.change))
        #expect(try session.ids(on: first) == [2, 3])
        #expect(try session.ids(on: second) == [9])
    }

    @Test func highlightsStayHighlights() async throws {
        let (session, first, second) = try await session(strokes: 1...1)
        let highlights = try #require(session.pages[first]?.loaded?.layer(forHighlights: true))
        #expect(session.perform(.ink(first, [.adding([try stroke(7), try stroke(8)], to: highlights)])))
        #expect(session.perform(try transfer([1, 7, 8], from: first, to: second, in: session).change))
        let page = try #require(session.pages[second]?.loaded)
        #expect(page.layer(forHighlights: true)?.strokes.map(\.id.value) == [7, 8])
        #expect(page.layer(forHighlights: false)?.strokes.map(\.id.value) == [1])
        #expect(session.pages[first]?.loaded?.layers.allSatisfy(\.strokes.isEmpty) == true)
    }

    /// Back on the first page, the old id belongs to a stroke that was erased there.
    @Test func aStrokeThatComesBackGetsANewID() async throws {
        let (session, first, second) = try await session(strokes: 1...1)
        #expect(session.perform(try transfer([1], from: first, to: second, in: session).change))
        let back = try transfer([1], from: second, to: first, in: session)
        #expect(session.perform(back.change))
        let ids = try session.ids(on: first)
        #expect(ids.count == 1)
        #expect(ids != [1])
        #expect(Set(ids.map(StrokeID.init)) == back.arrived(PageSelection(strokes: [StrokeID(value: 1)])).strokes)
    }

    /// Between two pages that exchange strokes, neither can be saved first without a gap. So there is no time for that.
    @Test func isSavedAtOnce() async throws {
        let (session, first, second) = try await session()
        await session.save()
        #expect(session.perform(try transfer([1], from: first, to: second, in: session).change))
        for _ in 0..<200 where session.hasUnsavedChanges {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!session.hasUnsavedChanges)
    }

    @Test func canBeUndoneWhileAPageIsLoading() async throws {
        let (session, first, second) = try await session()
        #expect(session.perform(try transfer([1], from: first, to: second, in: session).change))
        await session.save()
        session.unloadPages(except: [second])
        async let loading: Void = session.load(first)
        while session.pages[first] == nil { await Task.yield() }
        #expect(await session.undo() == first)
        await loading
        #expect(try session.ids(on: first) == [1, 2, 3])
        #expect(try session.ids(on: second).isEmpty)
    }

    /// Another program has put a stroke with the same id into a group.
    @Test func idsInGroupsAreTaken() async throws {
        let (session, first, _) = try await session(strokes: 1...1)
        let source = try #require(session.pages[first]?.loaded)
        let inner: JSONObject = [
            "type": .string("ink"), "id": .string(UUID().uuidString.lowercased()),
            "strokes": JSONValue([.object(try stroke(1).fields)]),
        ]
        let group: JSONObject = [
            "type": .string("group"), "id": .string(UUID().uuidString.lowercased()),
            "items": JSONValue([.object(inner)]),
        ]
        var page = Page.empty(width: 612, height: 792, background: Background())
        page.items.insert(.object(group), at: 0)
        let target = LoadedPage(page)
        #expect(target.isEditable)
        let one = PageSelection(strokes: [StrokeID(value: 1)])
        let transfer = try #require(PageTransfer(of: one, from: source, to: target, place: .identity))
        #expect(transfer.arrived(PageSelection(strokes: [StrokeID(value: 1)])).strokes != [StrokeID(value: 1)])
    }

    @Test func thereHasToBeSomethingToMove() async throws {
        let (session, first, second) = try await session()
        let pages = [first, second].compactMap { session.pages[$0]?.loaded }
        func transfer(_ stroke: UInt32, to target: LoadedPage) -> PageTransfer? {
            let selection = PageSelection(strokes: [StrokeID(value: stroke)])
            return PageTransfer(of: selection, from: pages[0], to: target, place: .identity)
        }
        #expect(transfer(99, to: pages[1]) == nil)
        #expect(transfer(1, to: pages[0]) == nil)
        #expect(transfer(1, to: pages[1]) != nil)
    }

    @Test func shapesMoveToo() async throws {
        let (session, first, second) = try await session(strokes: 1...1)
        let box = shape(x: 90, y: 90, width: 60, height: 60)
        #expect(session.add([box], to: first))
        let pages = try [first, second].map { try #require(session.pages[$0]?.loaded) }
        let selection = PageSelection(strokes: [StrokeID(value: 1)], items: [box.id])
        let place = PageTransform(a: 0.5, b: 0, c: 0, d: 0.5, e: 10, f: 20)
        let transfer = try #require(PageTransfer(of: selection, from: pages[0], to: pages[1], place: place))
        #expect(transfer.arrived(selection) == selection)
        #expect(session.perform(transfer.change))
        #expect(session.shapes(on: first).isEmpty)
        #expect(session.shapes(on: second).map(\.frame) == [PageRect(x: 55, y: 65, width: 30, height: 30)])
        #expect(try session.ids(on: second) == [1])
        #expect(await session.undo() == first)
        #expect(session.shapes(on: first) == [box])
        #expect(session.shapes(on: second).isEmpty)

        // The other page can have a shape with this id, for example after it was copied in a file manager.
        #expect(session.add([box], to: second))
        let full = try #require(session.pages[second]?.loaded)
        let again = try #require(PageTransfer(of: selection, from: pages[0], to: full, place: .identity))
        let new = again.arrived(selection).items
        #expect(new.isDisjoint(with: [box.id]) && new.count == 1)
        #expect(again.arrived(PageSelection(strokes: selection.strokes)).items.isEmpty)
    }

    /// Other software can have grouped a copy of the shape there, or covered all ink with a filled one.
    @Test func arrivesOnUnusualPages() async throws {
        let (session, first, second) = try await session(strokes: 1...1)
        let box = shape(x: 90, y: 90, width: 60, height: 60)
        session.add([box], to: first)
        let source = try #require(session.pages[first]?.loaded)
        let group: JSONObject = [
            "type": .string("group"), "id": .string(ItemID().description), "items": JSONValue([.object(box.fields)]),
        ]
        let cover = shape(x: 0, y: 0, width: 600, height: 700)
        let items = source.page.items.suffix(2) + [.object(group), .object(cover.fields)]
        let target = LoadedPage(
            Page(
                id: second,
                width: 612,
                height: 792,
                items: items.map { item in
                    guard var layer = item.object, layer["type"] == .string("ink") else { return item }
                    layer["strokes"] = JSONValue([])
                    return .object(layer)
                }
            )
        )
        let selection = PageSelection(strokes: [StrokeID(value: 1)], items: [box.id])
        let transfer = try #require(PageTransfer(of: selection, from: source, to: target, place: .identity))
        #expect(transfer.arrived(selection).items != [box.id])
        guard case .contents(let changes) = transfer.change else { return }
        var result = target
        for change in changes[second, default: []] { try result.apply(change) }
        #expect(result.contents == result.page.contents && result.isEditable)
        guard case .ink(let layer)? = result.contents.items.last else {
            Issue.record("the writing is covered")
            return
        }
        #expect(layer.strokes.map(\.id) == [StrokeID(value: 1)])
    }

    @Test func arrivesOnAnotherDevice() async throws {
        let (session, first, second) = try await session()
        await session.exchange()
        let other = try await setting.session("two")
        #expect(session.perform(try transfer([1, 2], from: first, to: second, in: session).change))
        await session.exchange()
        await other.exchange()
        #expect(try other.ids(on: first) == [3])
        #expect(try other.ids(on: second) == [1, 2])
    }
}

@Suite struct SavingOrderTests {
    private let pages = (0..<3).map { _ in PageID() }

    private func change(removed: Int = 0, inserted: Int = 0) throws -> [ContentChange] {
        let placed = try (0..<max(removed, inserted)).map {
            Placed(index: $0, element: try stroke(UInt32($0 + 1)))
        }
        return [
            .ink(InkChange(layer: 0, removed: Array(placed.prefix(removed)), inserted: Array(placed.prefix(inserted))))
        ]
    }

    /// A stroke must never be missing on both pages.
    @Test func destinationsComeFirst() throws {
        var unsaved = UnsavedChanges()
        unsaved.add([pages[0]: try change(inserted: 1)])
        // Something is erased on the second page, and then it gets a stroke from the first.
        unsaved.add([pages[1]: try change(removed: 1)])
        unsaved.add([pages[0]: try change(removed: 1), pages[1]: try change(inserted: 1)])
        #expect(unsaved.savingOrder == [pages[1], pages[0]])
        unsaved.add([pages[1]: try change(removed: 1), pages[2]: try change(inserted: 1)])
        #expect(unsaved.savingOrder == [pages[2], pages[1], pages[0]])
        unsaved.remove(pages[2])
        #expect(unsaved.savingOrder == [pages[1], pages[0]])
    }

    @Test func anExchangeBetweenTwoPagesStillEnds() throws {
        var unsaved = UnsavedChanges()
        unsaved.add([pages[0]: try change(removed: 1), pages[1]: try change(inserted: 1)])
        unsaved.add([pages[1]: try change(removed: 1), pages[0]: try change(inserted: 1)])
        #expect(Set(unsaved.savingOrder) == [pages[0], pages[1]])
        #expect(unsaved.savingOrder.count == 2)
    }
}
