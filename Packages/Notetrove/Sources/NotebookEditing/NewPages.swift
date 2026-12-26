public import Foundation
public import NotebookFormat

extension Page {
    /// An empty page with one layer for highlights below one for writing.
    ///
    /// The layers exist from the start. Two devices that each add a layer of their own have changed more than strokes,
    /// and their writing couldn't be combined.
    public static func empty(width: Double, height: Double, background: Background) -> Page {
        let highlights: JSONObject = [
            "type": .string("ink"), "id": .string(UUID().uuidString.lowercased()), "role": .string("highlight"),
            "blend": .string("multiply"), "strokes": JSONValue([]),
        ]
        let notes: JSONObject = [
            "type": .string("ink"), "id": .string(UUID().uuidString.lowercased()), "strokes": JSONValue([]),
        ]
        return Page(
            id: PageID(),
            width: width,
            height: height,
            background: background,
            items: [.object(highlights), .object(notes)]
        )
    }
}

/// The paper that a new notebook starts with.
public enum PaperSize: String, CaseIterable, Sendable {
    case letter, a4

    public var width: Double {
        switch self {
        case .letter: 612
        case .a4: 595
        }
    }

    public var height: Double {
        switch self {
        case .letter: 792
        case .a4: 842
        }
    }

    /// Letter where that is usual, and A4 elsewhere.
    public static func usual(in locale: Locale) -> PaperSize {
        let regions: Set<Locale.Region> = [.unitedStates, .canada, .mexico, .philippines, .chile, .colombia]
        return locale.region.map(regions.contains) ?? false ? .letter : .a4
    }
}

extension Background {
    static let ruled = Background(
        pattern: Pattern(kind: .ruled, spacing: 24, origin: PagePoint(x: 0, y: 96), margin: 72)
    )
}

extension Notebook {
    /// A notebook with one empty page.
    public static func new(size: PaperSize, pattern: Background.Pattern.Kind, by device: DeviceID) -> Notebook {
        let background =
            pattern == .ruled
            ? .ruled
            : Background(pattern: .init(kind: pattern, spacing: 18, origin: PagePoint(x: 0, y: 0), margin: nil))
        var page = Page.empty(width: size.width, height: size.height, background: background)
        page.clock = page.clock.advanced(by: device)
        var list = PageList(id: NotebookID(), pages: [page.id])
        list.clock = list.clock.advanced(by: device)
        return Notebook(pageList: list, pages: [page.id: page])
    }
}
