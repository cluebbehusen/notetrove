import Foundation
import NotebookEditing
import NotebookFormat
import NotebookStore
import Testing

@testable import NotebookUI

@MainActor
@Suite final class AppModelTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "AppModelTests-\(UUID().uuidString)")
    private let storeName = "AppModelTests-\(UUID().uuidString)"
    private let app: AppModel

    init() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = try #require(UserDefaults(suiteName: storeName))
        _ = try LibraryFolder(store).choose(folder)
        app = await AppModel.start(LibraryFolder(store))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: storeName)
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            print("could not remove \(folder.path): \(error)")
        }
    }

    private func create(_ title: String) async {
        await app.create(NewNotebook(title: title, folder: "", pattern: .ruled, size: .letter))
    }

    @Test func onlyOneNotebookOpensAtATime() async throws {
        await create("One")
        await app.close()
        await create("Two")
        await app.close()
        #expect(app.session == nil)

        async let first: Void = app.open(NotebookReference(title: "One"))
        async let second: Void = app.open(NotebookReference(title: "Two"))
        _ = await (first, second)
        let session = try #require(app.session)
        let title = app.openTitle
        await app.open(NotebookReference(title: title == "One" ? "Two" : "One"))
        #expect(app.session === session)
        #expect(app.openTitle == title)
        #expect(app.failure == nil)
    }

    /// Another device has added a page while the app was in the background.
    @Test func anOpenNotebookIsUpToDateAfterReturning() async throws {
        await create("Shared")
        let session = try #require(app.session)
        await app.pause()
        let other = Library(FolderLocation(folder), privateCopies: folder.appending(path: ".other"))
        let theirs = try await other.openNotebook(NotebookReference(title: "Shared"))
        var list = await theirs.copy.pageList
        let page = Page(id: PageID(), width: 612, height: 792, items: [])
        list.pages.append(page.id)
        list.clock = list.clock.advanced(by: theirs.device)
        _ = try await theirs.copy.save([page], pageList: list)
        _ = try await other.exchange(theirs)

        #expect(session.pageList.pages.count == 1)
        await app.resume()
        #expect(session.pageList.pages.count == 2)
    }
}
