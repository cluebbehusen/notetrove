import NotebookEditing
import NotebookFormat
import Testing

/// What belongs to a notebook as a whole.
@MainActor
@Suite struct NotebookSettingsTests {
    private let setting: Setting

    init() throws {
        setting = try Setting()
    }

    @Test func theCoverOfANotebookIsSavedAndCanBeUndone() async throws {
        let session = try await setting.session()
        #expect(!session.perform(.cover(nil)))
        #expect(session.perform(.cover("kyoto-sakura")))
        #expect(session.perform(.cover("observatory-orion")))
        #expect(await session.undo() == nil)
        #expect(session.pageList.cover == "kyoto-sakura")
        #expect(await session.close())
        #expect(try await setting.session().pageList.cover == "kyoto-sakura")
    }

    @Test func thePaperOfANotebookIsSavedAndCanBeUndone() async throws {
        let session = try await setting.session()
        #expect(session.perform(.paper(isAlwaysLight: true)))
        #expect(!session.perform(.paper(isAlwaysLight: true)))
        #expect(await session.undo() == nil)
        #expect(!session.pageList.isAlwaysLight)
        await session.redo()
        #expect(await session.close())
        #expect(try await setting.session().pageList.isAlwaysLight)
    }
}
