import Foundation
import NotebookFormat
import NotebookRender
import Observation
import PencilKit

/// A pen as someone has set it up.
struct Preset: Codable, Hashable, Identifiable {
    var id = UUID()
    var ink: String
    var color: UInt32
    /// The width of the mark at average pressure, in points of the page.
    var width: Double

    var isHighlighter: Bool { ink == Ink.marker.rawValue }

    init(_ ink: Ink, _ color: UInt32, width: Double) {
        self.ink = ink.rawValue
        self.color = color
        self.width = width
    }

    var inkType: Ink { Ink(rawValue: ink) ?? .pen }

    var pencilKitTool: PKInkingTool {
        PKInkingTool(inkType.pencilKitType, color: PageColor(rgba: color).platformColor, width: width)
    }

    static let usual = [
        Preset(.pen, 0x1C22_30FF, width: 2.4),
        Preset(.pen, 0x2C62_B8FF, width: 2.4),
        Preset(.pen, 0xC23B_2CFF, width: 2.4),
        Preset(.marker, 0xFFD5_4AFF, width: 16),
    ]
}

/// What the pen does when it touches a page.
enum Tool: Hashable {
    case pen(Preset.ID)
    case eraser
    case lasso
}

/// The tools of this iPad. They are the same in every notebook.
@Observable
final class ToolModel {
    enum Eraser: String, CaseIterable {
        case wholeStrokes, partial
    }

    var presets: [Preset] {
        didSet { save() }
    }
    var tool: Tool {
        didSet { if case .eraser = tool {} else { toolBeforeEraser = tool } }
    }
    var eraser: Eraser {
        didSet { store.set(eraser.rawValue, forKey: "eraser") }
    }
    /// The size of the partial eraser, in points of the screen.
    let eraserRadius: CGFloat = 9

    private var toolBeforeEraser: Tool
    private let store: UserDefaults

    init(_ store: UserDefaults = .standard) {
        self.store = store
        let presets = store.data(forKey: "presets").flatMap(Self.decode) ?? Preset.usual
        self.presets = presets
        tool = .pen(presets[0].id)
        toolBeforeEraser = .pen(presets[0].id)
        eraser = store.string(forKey: "eraser").flatMap(Eraser.init) ?? .wholeStrokes
    }

    var preset: Preset? {
        guard case .pen(let id) = tool else { return nil }
        return presets.first { $0.id == id }
    }

    /// Double-tapping the Pencil switches to the eraser and back.
    func toggleEraser() {
        tool = tool == .eraser ? toolBeforeEraser : .eraser
    }

    /// `nil` if the stored presets are from another version of the app. The usual ones are used then.
    private static func decode(_ data: Data) -> [Preset]? {
        do {
            let presets = try JSONDecoder().decode([Preset].self, from: data)
            return presets.isEmpty ? nil : presets
        } catch {
            return nil
        }
    }

    private func save() {
        do {
            store.set(try JSONEncoder().encode(presets), forKey: "presets")
        } catch {
            assertionFailure("presets can always be encoded")
        }
    }
}
