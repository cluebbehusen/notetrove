import Foundation
import Testing

@testable import NotebookStore

/// The system calls these methods when another program changes something in the folder.
@Suite struct FolderPresenterTests {
    private let root = URL(filePath: "/Library")
    private let old = URL(filePath: "/Library/Old.notetrove")
    private let new = URL(filePath: "/Library/New.notetrove")

    private func reports(_ change: (FolderPresenter) -> Void) async -> [URL] {
        let stream: AsyncStream<URL>
        do {
            let presenter = FolderPresenter(root)
            stream = presenter.changes
            change(presenter)
        }
        // The stream ends together with the presenter.
        return await stream.reduce(into: []) { $0.append($1) }
    }

    @Test func aMoveIsReportedForBothPlaces() async {
        #expect(await reports { $0.presentedSubitem(at: old, didMoveTo: new) } == [old, new])
    }

    @Test func newAndChangedNotebooksAreReported() async {
        let urls = await reports {
            $0.presentedSubitemDidAppear(at: new)
            $0.presentedSubitemDidChange(at: old)
            $0.presentedItemDidChange()
        }
        #expect(urls == [new, old, root])
    }

    @Test func everyListenerGetsEveryChange() async {
        let presenter = FolderPresenter(root)
        var (first, second) = (presenter.changes.makeAsyncIterator(), presenter.changes.makeAsyncIterator())
        presenter.presentedSubitemDidChange(at: old)
        #expect(await first.next() == old)
        #expect(await second.next() == old)
    }
}
