import NotebookEditing
import NotebookFormat
import NotebookGeometry
import UIKit

/// What someone can do with a selection.
enum SelectionAction {
    /// How it looks.
    enum Look {
        case color(UInt32)
        /// `nil` for shapes that are only an outline.
        case fill(UInt32?)
        case lineWidth(Double)
        case dash(LineStyle.Dash)
        case route(PageConnector.Route)
        /// Adds a head to an end of a connector, or removes it.
        case toggleHead(atStart: Bool)
    }

    /// Where it is, next to and above other things.
    enum Arrangement {
        case align(ShapeAlignment)
        case distribute(ShapeAxis)
        case order(toFront: Bool)
        case lock(Bool)
    }

    case delete
    case duplicate
    /// Begins to type in a shape or on a connector.
    case type
    case group
    case ungroup
    case look(Look)
    case arrange(Arrangement)
}

/// What is selected and how it looks, for the bar above it.
struct SelectionStyle: Equatable {
    let items: [PageItem]
    /// Whether an item is selected without anything else.
    let isAlone: Bool
    let isLocked: Bool
    /// How many things can be aligned with each other.
    let units: Int
    let canGroup: Bool

    /// A connector that is selected alone.
    var connector: PageConnector? { isAlone ? items[0].connector : nil }

    /// Whether something can be typed there.
    var canHaveText: Bool { isAlone && !isLocked && items[0].canHaveText }

    var isGroup: Bool {
        if isAlone, case .group = items[0] { true } else { false }
    }

    /// The first one speaks for all.
    var line: LineStyle? {
        items.flatMap(\.nested).lazy.compactMap { $0.shape?.stroke ?? $0.connector?.stroke }.first
    }

    /// Whether there is anything with a line or an area.
    var canBeStyled: Bool { line != nil || hasShapes }

    var hasShapes: Bool { items.flatMap(\.nested).contains { $0.shape != nil } }
    var fill: PageColor? { items.flatMap(\.nested).lazy.compactMap(\.shape).first?.fill }
}

extension SelectionController {
    func perform(_ action: SelectionAction) {
        guard let selection else { return }
        switch action {
        case .delete: change(selection.all, on: selection.page, strokes: { _ in [] }, items: { _ in [] })
        case .duplicate: duplicate(selection)
        case .type: type()
        case .group: group(selection)
        case .ungroup: ungroup(selection)
        case .look(let look): perform(look, on: selection)
        case .arrange(let arrangement): perform(arrangement, on: selection)
        }
        refresh()
    }

    private func perform(_ look: SelectionAction.Look, on selection: Selection) {
        switch look {
        case .color(let color):
            let color = PageColor(rgba: color)
            change(
                selection.chosen,
                on: selection.page,
                strokes: { [$0.colored(color)] },
                items: { [$0.colored(color)] }
            )
        case .fill(let color):
            perform(on: selection.page) { $0.filling(selection.chosen, with: color.map(PageColor.init(rgba:))) }
        case .lineWidth(let width): changeItems { $0.lined { $0.width = width } }
        case .dash(let dash): changeItems { $0.lined { $0.dash = dash } }
        case .route(let route): changeConnector { $0.route = route }
        case .toggleHead(true): changeConnector { $0.start = $0.start == .none ? .arrow : .none }
        case .toggleHead(false): changeConnector { $0.end = $0.end == .none ? .arrow : .none }
        }
    }

    private func perform(_ arrangement: SelectionAction.Arrangement, on selection: Selection) {
        perform(on: selection.page) { page in
            switch arrangement {
            case .align(let alignment): page.aligning(selection.chosen, with: selection.all, alignment)
            case .distribute(let axis): page.distributing(selection.chosen, with: selection.all, axis)
            case .order(let isFront): page.ordering(selection.all, toFront: isFront)
            case .lock(let isLocked): page.locking(selection.chosen, isLocked)
            }
        }
        switch arrangement {
        // Shapes can now lie on something that doesn't belong to them.
        case .align, .distribute:
            select(selection.chosen, onlyWith: selection.all, besides: selection.others, on: selection.page)
        case .order, .lock: break
        }
    }

    private func duplicate(_ selection: Selection) {
        let page = selection.page
        var (copies, all) = (PageSelection(), PageSelection())
        // At the edge of the page, the copy goes to the other side.
        let distance = PageTransform.translation(
            x: selection.bounds.midX + 14 < page.bounds.maxX ? 14 : -14,
            y: selection.bounds.midY + 14 < page.bounds.maxY ? 14 : -14
        )
        guard let loaded = pages.session.pages[page.page]?.loaded else { return }
        let nested = loaded.nestedIDs(of: selection.all)
        var newIDs = StrokeNames(on: loaded)
        change(
            selection.all,
            on: page,
            strokes: { stroke in
                let copy = stroke.copy(as: newIDs.next()).moved(by: distance)
                all.strokes.insert(copy.id)
                if selection.chosen.strokes.contains(stroke.id) { copies.strokes.insert(copy.id) }
                return [stroke, copy]
            },
            items: { item in
                let copy = item.copy(as: ItemID()) { newIDs.next() }.moved(by: distance, with: nested)
                all.items.insert(copy.id)
                if selection.chosen.items.contains(item.id) { copies.items.insert(copy.id) }
                return [item, copy]
            }
        )
        select(copies, onlyWith: all, on: page)
    }

    private func group(_ selection: Selection) {
        var group: ItemID?
        perform(on: selection.page) { page in
            let result = page.grouping(selection.all)
            group = result?.group
            return result?.changes ?? []
        }
        if let group { select(PageSelection(items: [group]), besides: selection.others, on: selection.page) }
    }

    private func ungroup(_ selection: Selection) {
        var members: PageSelection?
        perform(on: selection.page) { page in
            let result = selection.item.flatMap { page.ungrouping($0.id) }
            members = result?.members
            return result?.changes ?? []
        }
        if let members { select(members, besides: selection.others, on: selection.page) }
    }

    // MARK: Changes

    private func changeItems(_ change: (PageItem) -> PageItem) {
        guard let selection else { return }
        self.change(selection.chosen, on: selection.page) { [change($0)] }
    }

    private func changeConnector(_ change: (inout PageConnector) -> Void) {
        guard var connector = selection?.item?.connector else { return }
        change(&connector)
        changeItems { _ in .connector(connector) }
    }

    /// Puts others in the place of these strokes and items, in one step.
    @discardableResult
    func change(
        _ selection: PageSelection,
        on page: PageView,
        strokes: (Stroke) -> [Stroke] = { [$0] },
        items: (PageItem) -> [PageItem]
    ) -> Bool {
        perform(on: page) { $0.changes(of: selection, strokes: strokes, items: items) }
    }

    func move(_ selection: PageSelection, on page: PageView, by place: PageTransform) {
        perform(on: page) { $0.moving(selection, by: place) }
    }

    /// Returns `false` if there is nothing to change, or if it isn't possible.
    @discardableResult
    private func perform(on page: PageView, _ changes: (LoadedPage) -> [ContentChange]) -> Bool {
        guard let loaded = pages.session.pages[page.page]?.loaded else { return false }
        let changes = changes(loaded)
        guard !changes.isEmpty else { return false }
        defer { pages.show(page.page) }
        return pages.session.perform(.contents([page.page: changes]))
    }
}
