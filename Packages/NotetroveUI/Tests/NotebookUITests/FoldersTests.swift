import Foundation
import NotebookStore
import Testing

@testable import NotebookUI

@MainActor
@Suite final class FoldersTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "FoldersTests-\(UUID().uuidString)")
    private let storeName = "FoldersTests-\(UUID().uuidString)"
    private let app: AppModel
    private var library: LibraryModel { app.library }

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

    private func createNotebook(_ title: String, in folder: String) async {
        await app.create(NewNotebook(title: title, folder: folder, paper: PaperChoice()))
        await app.close()
    }

    @Test(arguments: [
        ("Physics", "Physics"), ("  Labs\n", "Labs"), ("A/B: C", "A-B- C"), (".hidden", "hidden"), (". .x", "x"),
        ("Notes.notetrove", "Notes"), ("Notes.Notetrove .notetrove ", "Notes"), ("...", ""), ("", ""),
        (".notetrove", "notetrove"),
    ])
    func everyNameCanBeSeen(_ typed: String, _ name: String) {
        #expect(FolderPath.fileName(typed) == name)
    }

    @Test func foldersCanBeInsideOthers() async throws {
        #expect(try await library.addFolder("Physics", in: "") == "Physics")
        #expect(try await library.addFolder("Labs", in: "Physics") == "Physics/Labs")
        #expect(try await library.addFolder("physics", in: "") == "physics 2")
        #expect(try await library.addFolder(" ", in: "") == nil)
        #expect(library.folders == ["Physics", "physics 2", "Physics/Labs"])
        #expect(library.targets(for: "Physics") == ["physics 2"])
        #expect(library.targets(for: "Physics/Labs") == ["", "physics 2"])
    }

    @Test func aRenamedFolderKeepsItsNotebooks() async throws {
        _ = try await library.addFolder("Physics", in: "")
        _ = try await library.addFolder("Labs", in: "Physics")
        await createNotebook("Pendulum", in: "Physics/Labs")
        library.section = .folder("Physics/Labs")

        #expect(await app.renameFolder("Physics", to: "Science") == "Science")
        #expect(library.section == .folder("Science/Labs"))
        #expect(library.notebookCount(in: "Science") == 1)
        #expect(library.entries(in: .folder("Science/Labs")).map(\.reference.title) == ["Pendulum"])
        #expect(try await library.renameFolder("Science", to: "science") == "science")
        #expect(app.failure == nil)
    }

    @Test func aFolderKeepsItsPlaceIfNothingHasChanged() async throws {
        _ = try await library.addFolder("Physics", in: "")
        #expect(try await library.renameFolder("Physics", to: "Physics") == "Physics")
        #expect(try await library.renameFolder("Physics", to: "/") == "-")
        library.section = .recents
        #expect(await app.renameFolder("-", to: "Science") == "Science")
        #expect(library.section == .recents)
    }

    /// A temporary folder has no trash. A UI test deletes a folder in a place that has one.
    @Test func withoutATrashOnlyAnEmptyFolderIsDeleted() async throws {
        _ = try await library.addFolder("Physics", in: "")
        _ = try await library.addFolder("Empty", in: "")
        await createNotebook("Pendulum", in: "Physics")
        #expect(await !app.deleteFolder("Physics"))
        #expect(app.failure?.message == "Please empty it first.")
        #expect(library.notebookCount(in: "Physics") == 1)
        library.section = .folder("Empty")
        #expect(await app.deleteFolder("Empty"))
        #expect(library.section == .all)
        #expect(library.folders == ["Physics"])
    }

    @Test func aMovedNotebookKeepsItsName() async throws {
        let odd = NotebookReference(title: "Report.notetrove")
        await createNotebook("Report", in: "")
        try await library.library.rename(NotebookReference(title: "Report"), to: odd)
        _ = try await library.addFolder("Physics", in: "")
        try await library.move(odd, to: "Physics")
        #expect(library.entries.map(\.reference.title) == ["Report.notetrove"])
        #expect(library.freeReference(title: "Report.notetrove", folder: "").title == "Report")
    }

    @Test func aFolderThatIsGoneIsReported() async throws {
        _ = try await library.addFolder("Physics", in: "")
        try FileManager.default.removeItem(at: folder.appending(path: "Physics"))
        let new = await app.renameFolder("Physics", to: "Science")
        #expect(new == nil)
        #expect(app.failure?.title == "“Physics” could not be renamed.")
        #expect(library.folders.isEmpty)
    }
}
