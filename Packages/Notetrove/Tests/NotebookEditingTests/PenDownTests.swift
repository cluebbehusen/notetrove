import NotebookFormat
import Testing

@testable import NotebookEditing

/// What has to wait while the pen is down.
@MainActor
@Suite struct PenDownTests {
    private let setting: Setting

    init() throws {
        setting = try Setting()
    }

    /// The other device deletes the page on which something is being written.
    @Test(.timeLimit(.minutes(1))) func aDeletedPageStaysUnderThePen() async throws {
        let one = try await setting.session("one")
        let first = try #require(one.pageList.pages.first)
        one.addPage(after: first)
        await one.exchange()
        let two = try await setting.session("two")
        let page = two.pageList.pages[1]
        await two.load(page)
        #expect(one.perform(.deletePage(page)))
        await one.exchange()
        async let exchange: Void = two.exchange()
        await Task.yield()
        two.isPenDown = true
        await exchange
        #expect(two.pages[page]?.loaded != nil && two.pageList.pages.count == 2)
        let layer = try #require(two.pages[page]?.loaded?.layer(forHighlights: false))
        #expect(two.perform(.ink(page, [.adding(try stroke(1), to: layer)])))
        two.isPenDown = false
        await two.waitForPen()
        await two.exchange()
        await one.exchange()
        // Writing counts more than deleting.
        #expect(two.pageList.pages.contains(page) && one.pageList.pages.contains(page))
        #expect(two.pages[page]?.loaded?.layers.flatMap(\.strokes).count == 1)
    }

    /// Someone types in a shape of the page.
    @Test(.timeLimit(.minutes(1))) func aPageIsNotReplacedWhileSomeoneTypes() async throws {
        let one = try await setting.session("one")
        let two = try await setting.session("two")
        try one.write(try stroke(1))
        await one.exchange()
        two.isTyping = true
        await two.exchange()
        #expect(try two.ids().isEmpty)
        two.isTyping = false
        while try two.ids().isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(try two.ids() == [1])
    }

    @Test(.timeLimit(.minutes(1))) func undoCanWaitForThePen() async throws {
        let session = try await setting.session()
        session.isPenDown = true
        let start = ContinuousClock.now
        await session.waitForPen(until: start + .milliseconds(20))
        #expect(session.isPenDown && ContinuousClock.now - start >= .milliseconds(20))
        async let end: Void = session.waitForPen()
        try session.write(try stroke(1))
        session.isPenDown = false
        await end
        #expect(try session.ids() == [1])
    }
}
