import Foundation
import NotebookFormat
import Observation

/// Settings that belong to this iPad and not to a notebook.
@Observable
final class AppSettings {
    enum Paper: String, CaseIterable {
        case matchSystem, alwaysLight
    }

    var paper: Paper {
        didSet { store.set(paper.rawValue, forKey: "paper") }
    }

    /// Without a Pencil there is no other way to write. With one, fingers scroll.
    var drawsWithFinger: Bool {
        didSet { store.set(drawsWithFinger, forKey: "drawsWithFinger") }
    }

    var railEdge: RailEdge {
        didSet { store.set(railEdge.rawValue, forKey: "railEdge") }
    }

    var palette: PaletteLayout.Shape {
        didSet { store.set(palette.rawValue, forKey: "palette") }
    }

    /// A notebook can ask for light paper, whatever the setting.
    func showsDarkPaper(for pageList: PageList?, isDark: Bool) -> Bool {
        isDark && paper == .matchSystem && pageList?.isAlwaysLight != true
    }

    private let store: UserDefaults

    init(_ store: UserDefaults = .standard) {
        self.store = store
        paper = store.string(forKey: "paper").flatMap(Paper.init) ?? .matchSystem
        drawsWithFinger = store.bool(forKey: "drawsWithFinger")
        railEdge = store.string(forKey: "railEdge").flatMap(RailEdge.init) ?? .left
        palette = store.string(forKey: "palette").flatMap(PaletteLayout.Shape.init) ?? .arc
    }
}
