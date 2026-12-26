import Foundation
import NotebookFormat
import Testing

@testable import NotebookUI

@MainActor
@Suite final class ToolModelTests {
    private let store: UserDefaults
    private let storeName = "ToolModelTests-\(UUID().uuidString)"

    init() throws {
        store = try #require(UserDefaults(suiteName: storeName))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: storeName)
    }

    @Test func presetsAreRemembered() {
        let tools = ToolModel(store)
        #expect(tools.preset == tools.presets[0])
        tools.presets[1].width = 5
        tools.presets[1].ink = Ink.pencil.rawValue
        tools.eraser = .partial
        let next = ToolModel(store)
        #expect(next.presets == tools.presets)
        #expect(next.presets[1].inkType == .pencil)
        #expect(next.eraser == .partial)
    }

    @Test(arguments: [Data(), Data("[]".utf8), Data("{}".utf8)])
    func unusablePresetsAreReplaced(data: Data) {
        store.set(data, forKey: "presets")
        #expect(ToolModel(store).presets.count == 4)
    }

    @Test func hiddenPensComeBackUnchanged() {
        let tools = ToolModel(store)
        tools.presetCount = 8
        tools.presets[7].width = 20
        tools.tool = .pen(tools.presets[7].id)
        tools.presetCount = 2
        #expect(tools.presets.count == 2)
        #expect(tools.preset == tools.presets[0])
        let next = ToolModel(store)
        #expect(next.presets == tools.presets)
        next.presetCount = 8
        #expect(next.presets.count == 8)
        #expect(next.presets[7].width == 20)
    }

    @Test(arguments: [(-3, 1), (0, 1), (99, 8)])
    func aStoredCountIsKeptInRange(stored: Int, count: Int) {
        store.set(stored, forKey: "presetCount")
        #expect(ToolModel(store).presets.count == count)
    }

    @Test func switchesToThePreviousTool() {
        let tools = ToolModel(store)
        tools.tool = .pen(tools.presets[3].id)
        tools.tool = .lasso
        tools.switchToPreviousTool()
        #expect(tools.preset == tools.presets[3])
        tools.switchToPreviousTool()
        #expect(tools.tool == .lasso)
        tools.presetCount = 2
        tools.switchToPreviousTool()
        #expect(tools.tool == .lasso)
    }

    @Test func theEraserDoesNotGoBackToAHiddenPen() {
        let tools = ToolModel(store)
        tools.tool = .pen(tools.presets[3].id)
        tools.toggleEraser()
        tools.presetCount = 2
        #expect(tools.tool == .eraser)
        tools.toggleEraser()
        #expect(tools.preset == tools.presets[0])
    }

    @Test func theRailGoesToTheNearestEdge() {
        let size = CGSize(width: 744, height: 1040)
        #expect(RailEdge(nearestTo: CGPoint(x: 100, y: 500), in: size) == .left)
        #expect(RailEdge(nearestTo: CGPoint(x: 700, y: 900), in: size) == .right)
        #expect(RailEdge(nearestTo: CGPoint(x: 372, y: 900), in: size) == .bottom)
        let settings = AppSettings(store)
        settings.railEdge = .bottom
        settings.palette = .box
        #expect(AppSettings(store).railEdge == .bottom)
        #expect(AppSettings(store).palette == .box)
    }

    @Test func theEraserGoesBackToTheToolBefore() {
        let tools = ToolModel(store)
        tools.tool = .lasso
        tools.toggleEraser()
        #expect(tools.tool == .eraser)
        #expect(tools.preset == nil)
        tools.toggleEraser()
        #expect(tools.tool == .lasso)
        tools.tool = .pen(tools.presets[2].id)
        tools.tool = .eraser
        tools.toggleEraser()
        #expect(tools.preset == tools.presets[2])
    }

    @Test func aNotebookCanAskForLightPaper() {
        let settings = AppSettings(store)
        var list = PageList(id: NotebookID(), pages: [PageID()])
        #expect(settings.showsDarkPaper(for: list, isDark: true))
        #expect(!settings.showsDarkPaper(for: list, isDark: false))
        list.isAlwaysLight = true
        #expect(!settings.showsDarkPaper(for: list, isDark: true))
        settings.paper = .alwaysLight
        #expect(!settings.showsDarkPaper(for: nil, isDark: true))
        #expect(AppSettings(store).paper == .alwaysLight)
    }
}
