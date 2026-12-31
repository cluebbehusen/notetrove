import Foundation
public import NotebookFormat

extension Page {
    /// An empty page with one layer for highlights below one for writing.
    ///
    /// The layers exist from the start. Two devices that each add a layer of their own have changed more than strokes,
    /// and their writing couldn't be combined.
    public static func empty(width: Double, height: Double, background: Background) -> Page {
        Page(
            id: PageID(),
            width: width,
            height: height,
            background: background,
            items: [inkLayer(forHighlights: true), inkLayer(forHighlights: false)]
        )
    }

    /// An empty canvas, with the same layers as a page.
    public static func emptyCanvas() -> Page {
        Page(canvas: PageID(), items: [inkLayer(forHighlights: true), inkLayer(forHighlights: false)])
    }

    static func inkLayer(forHighlights isHighlight: Bool, strokes: [Stroke] = []) -> JSONValue {
        var layer: JSONObject = [
            "type": .string("ink"), "id": .string(ItemID().description),
            "strokes": JSONValue(strokes.map { .object($0.fields) }),
        ]
        if isHighlight {
            layer["role"] = .string("highlight")
            layer["blend"] = .string("multiply")
        }
        return .object(layer)
    }
}

extension Background {
    /// Lines for writing begin below a heading, and right of a margin. Small paper has less room for both.
    static func ruled(on size: PaperSize) -> Background {
        let spacing = 24.0
        let top = min(max((size.height / 8 / spacing).rounded(), 1), 4) * spacing
        let margin = min((size.width / 8).rounded(), 72)
        return Background(
            pattern: Pattern(kind: .ruled, spacing: spacing, origin: PagePoint(x: 0, y: top), margin: margin)
        )
    }

    public static func new(_ pattern: Pattern.Kind, on size: PaperSize) -> Background {
        guard pattern != .ruled else { return ruled(on: size) }
        return Background(pattern: Pattern(kind: pattern, spacing: 18, origin: PagePoint(x: 0, y: 0), margin: nil))
    }
}

extension Notebook {
    /// A notebook with one empty page.
    public static func new(size: PaperSize, pattern: Background.Pattern.Kind, by device: DeviceID) -> Notebook {
        var page = Page.empty(width: size.width, height: size.height, background: .new(pattern, on: size))
        page.clock = page.clock.advanced(by: device)
        var list = PageList(id: NotebookID(), pages: [page.id])
        list.clock = list.clock.advanced(by: device)
        return Notebook(pageList: list, pages: [page.id: page])
    }
}
