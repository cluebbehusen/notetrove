import NotebookFormat
import NotebookStore
import Testing

@testable import NotebookEditing

/// Undo after another device has changed the notebook.
@MainActor
@Suite struct MergedSessionTests {
    private let setting: Setting

    init() throws {
        setting = try Setting()
    }

    @Test func undoDoesNotBringBackAPageThatWasDeletedElsewhere() async throws {
        let one = try await setting.session()
        let first = try #require(one.pageList.pages.first)
        try one.write(try stroke(1))
        one.addPage(after: first)
        let second = one.pageList.pages[1]
        try one.write(try stroke(2), on: second)
        try one.write(try stroke(3), on: second)
        await one.exchange()

        let two = try await setting.session("two")
        #expect(two.perform(.deletePage(second)))
        await two.exchange()
        await one.exchange()
        #expect(one.pageList.pages == [first])
        #expect(one.pages[second] == nil)

        #expect(await one.undo() == first)
        #expect(!one.canUndo)
        #expect(one.pageList.pages == [first])
        #expect(try one.ids().isEmpty)
    }

    /// The places in the steps don't fit anymore.
    @Test func undoLeavesThePagesOfOthersInTheirOrder() async throws {
        let one = try await setting.session()
        let first = try #require(one.pageList.pages.first)
        one.addPage(after: first)
        let second = one.pageList.pages[1]
        #expect(one.perform(.movePage(second, index: 0)))
        await one.exchange()

        let two = try await setting.session("two")
        two.addPage(after: second)
        await two.exchange()
        await one.exchange()
        let pages = one.pageList.pages
        #expect(pages.count == 3)
        #expect(!one.canUndo)
        await one.undo()
        #expect(one.pageList.pages == pages)
    }

    /// A save compares revisions to find out whether someone has gone on writing.
    @Test func aPageThatComesBackHasANewRevision() async throws {
        let session = try await setting.session()
        let first = try #require(session.pageList.pages.first)
        session.addPage(after: first)
        let second = session.pageList.pages[1]
        try session.write(try stroke(1), on: second)
        let before = try #require(session.pages[second]?.loaded)
        #expect(session.perform(.deletePage(second)))
        await session.undo()
        let after = try #require(session.pages[second]?.loaded)
        #expect(after == before)
        #expect(after.revision > before.revision)
    }

    /// Someone has written on the page in the meantime, so it is more important than the deletion.
    @Test func aPageWithUnsavedWritingStays() async throws {
        let one = try await setting.session()
        let first = try #require(one.pageList.pages.first)
        one.addPage(after: first)
        let second = one.pageList.pages[1]
        await one.exchange()
        let two = try await setting.session("two")
        #expect(two.perform(.deletePage(second)))
        await two.exchange()

        try one.write(try stroke(5), on: second)
        await one.exchange()
        #expect(one.pageList.pages.contains(second))
        #expect(try one.ids(on: second) == [5])
        #expect(one.notes == [.editedAfterDeletion(second)])
    }

    @Test func aReportedChangeDoesNotSendWhatIsBeingWritten() async throws {
        let one = try await setting.session("one")
        let two = try await setting.session("two")
        try one.write(try stroke(1))
        await one.exchange()
        await two.exchangeIfIdle()
        #expect(try two.ids() == [1])
        try two.write(try stroke(2, x: 400))
        await two.exchangeIfIdle()
        #expect(two.hasUnsavedChanges)
    }
}
