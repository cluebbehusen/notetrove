import Foundation
import NotebookFormat
import NotebookRender
import Observation
import PencilKit

/// A pen as someone has set it up.
struct Preset: Codable, Hashable, Identifiable {
    private struct Style: Codable, Hashable {
        let color: UInt32
        let width: Double
    }

    var id = UUID()
    private(set) var ink: String
    var color: UInt32
    /// The width of the mark at average pressure, in points of the page.
    var width: Double
    /// What the other inks were set to when this pen had them last.
    private var otherStyles: [String: Style]?

    var isHighlighter: Bool { ink == Ink.marker.rawValue }

    init(_ ink: Ink, _ color: UInt32, width: Double) {
        self.ink = ink.rawValue
        self.color = color
        self.width = width
    }

    var inkType: Ink { Ink(rawValue: ink) ?? .pen }

    /// Changes to another ink, with the color and the width that it had the last time.
    mutating func use(_ new: Ink) {
        guard new != inkType else { return }
        let style = otherStyles?[new.rawValue] ?? firstStyle(for: new)
        otherStyles = (otherStyles ?? [:]).merging([ink: Style(color: color, width: width)]) { $1 }
        ink = new.rawValue
        color = style.color
        width = style.width
    }

    /// A pen keeps its color when it gets a new ink. Only highlighters have colors of their own.
    private func firstStyle(for new: Ink) -> Style {
        let usual = Self.usual.first { $0.inkType == new } ?? Self.usual[0]
        return Style(color: isHighlighter || new == .marker ? usual.color : color, width: usual.width)
    }

    /// What can be chosen. PencilKit doesn't draw a pencil or a fountain pen any thinner.
    var widths: ClosedRange<Double> {
        switch inkType {
        case .marker: 8...28
        case .pencil: 2.4...10
        case .fountain: 1.5...10
        default: 1...8
        }
    }

    var pencilKitTool: PKInkingTool {
        PKInkingTool(inkType.pencilKitType, color: PageColor(rgba: color).platformColor, width: width)
    }

    /// As many as someone can have. The first ones are shown until someone asks for more.
    static let usual = [
        Preset(.pen, 0x1C22_30FF, width: 2.4),
        Preset(.pen, 0x2C62_B8FF, width: 2.4),
        Preset(.pen, 0xC23B_2CFF, width: 2.4),
        Preset(.marker, 0xFFD5_4AFF, width: 16),
        Preset(.pencil, 0x6B72_80FF, width: 3),
        Preset(.pen, 0x2E7D_32FF, width: 2.4),
        Preset(.fountain, 0x1C22_30FF, width: 4),
        Preset(.marker, 0x7CC9_F5FF, width: 16),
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

    static let presetCounts = 1...Preset.usual.count

    /// The pens in the rail.
    var presets: [Preset] {
        get { Array(allPresets.prefix(presetCount)) }
        set { allPresets.replaceSubrange(..<min(presetCount, allPresets.count), with: newValue) }
    }
    /// How many pens are in the rail. The others are kept, so that they come back unchanged.
    var presetCount: Int {
        didSet {
            store.set(presetCount, forKey: "presetCount")
            if !isInRail(tool) { tool = .pen(allPresets[0].id) }
        }
    }
    var tool: Tool {
        didSet {
            guard tool != oldValue else { return }
            previousTool = oldValue
            if tool != .eraser { toolBeforeEraser = tool }
        }
    }
    var eraser: Eraser {
        didSet { store.set(eraser.rawValue, forKey: "eraser") }
    }
    /// The size of the partial eraser, in points of the screen.
    let eraserRadius: CGFloat = 9

    private var allPresets: [Preset] {
        didSet { save() }
    }
    private var toolBeforeEraser: Tool
    private var previousTool: Tool
    private let store: UserDefaults

    init(_ store: UserDefaults = .standard) {
        self.store = store
        let presets = store.data(forKey: "presets").flatMap(Self.decode) ?? []
        allPresets = presets + Preset.usual.dropFirst(presets.count)
        let count = store.object(forKey: "presetCount") == nil ? 4 : store.integer(forKey: "presetCount")
        presetCount = min(max(count, Self.presetCounts.lowerBound), Self.presetCounts.upperBound)
        let first = Tool.pen(presets.first?.id ?? Preset.usual[0].id)
        tool = first
        toolBeforeEraser = first
        previousTool = first
        eraser = store.string(forKey: "eraser").flatMap(Eraser.init) ?? .wholeStrokes
    }

    var preset: Preset? {
        guard case .pen(let id) = tool else { return nil }
        return presets.first { $0.id == id }
    }

    func switchToPreviousTool() {
        guard isInRail(previousTool) else { return }
        tool = previousTool
    }

    /// Someone can have hidden a pen since it was used last.
    private func isInRail(_ tool: Tool) -> Bool {
        guard case .pen(let id) = tool else { return true }
        return presets.contains { $0.id == id }
    }

    /// Double-tapping the Pencil switches to the eraser and back.
    func toggleEraser() {
        guard tool == .eraser else {
            tool = .eraser
            return
        }
        tool = isInRail(toolBeforeEraser) ? toolBeforeEraser : .pen(allPresets[0].id)
    }

    /// `nil` if the stored presets are from another version of the app. The usual ones are used then.
    private static func decode(_ data: Data) -> [Preset]? {
        do {
            return Array(try JSONDecoder().decode([Preset].self, from: data).prefix(Preset.usual.count))
        } catch {
            return nil
        }
    }

    private func save() {
        do {
            store.set(try JSONEncoder().encode(allPresets), forKey: "presets")
        } catch {
            assertionFailure("presets can always be encoded")
        }
    }
}
