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
        #expect(ToolModel(store).presets.count == Preset.usual.count)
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
