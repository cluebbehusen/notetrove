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

    /// Whether a rough shape becomes a clean one when the pen rests at its end.
    var holdsToMakeShapes: Bool {
        didSet { store.set(holdsToMakeShapes, forKey: "holdsToMakeShapes") }
    }

    /// Whether shapes line up with others while they are moved.
    var snapsToShapes: Bool {
        didSet { store.set(snapsToShapes, forKey: "snapsToShapes") }
    }

    var railEdge: RailEdge {
        didSet { store.set(railEdge.rawValue, forKey: "railEdge") }
    }

    var palette: PaletteLayout.Shape {
        didSet { store.set(palette.rawValue, forKey: "palette") }
    }

    /// What someone has chosen last for a new page or notebook. Hardly anyone uses many kinds of paper.
    var newPaper: PaperChoice {
        didSet {
            do {
                store.set(try JSONEncoder().encode(newPaper.settled), forKey: "newPaper")
            } catch {
                assertionFailure("paper can always be encoded")
            }
        }
    }

    /// The tutorial opens by itself only once.
    var hasSeenTutorial: Bool {
        didSet { store.set(hasSeenTutorial, forKey: "hasSeenTutorial") }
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
        snapsToShapes = store.object(forKey: "snapsToShapes") as? Bool ?? true
        holdsToMakeShapes = store.object(forKey: "holdsToMakeShapes") as? Bool ?? true
        railEdge = store.string(forKey: "railEdge").flatMap(RailEdge.init) ?? .left
        palette = store.string(forKey: "palette").flatMap(PaletteLayout.Shape.init) ?? .arc
        hasSeenTutorial = store.bool(forKey: "hasSeenTutorial")
        newPaper = store.data(forKey: "newPaper").flatMap(Self.paper) ?? PaperChoice()
    }

    /// `nil` if another version of the app has stored it in a different way.
    private static func paper(from data: Data) -> PaperChoice? {
        do {
            return try JSONDecoder().decode(PaperChoice.self, from: data)
        } catch {
            return nil
        }
    }
}
