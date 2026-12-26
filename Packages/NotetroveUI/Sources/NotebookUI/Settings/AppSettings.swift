import Foundation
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

    private let store: UserDefaults

    init(_ store: UserDefaults = .standard) {
        self.store = store
        paper = store.string(forKey: "paper").flatMap(Paper.init) ?? .matchSystem
        drawsWithFinger = store.bool(forKey: "drawsWithFinger")
    }
}
