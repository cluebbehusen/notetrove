import Foundation
import NotebookFormat
import NotebookStore
import Testing
import UIKit

@testable import NotebookUI

@MainActor
@Suite final class CoverTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "CoverTests-\(UUID().uuidString)")
    private let storeName = "CoverTests-\(UUID().uuidString)"
    private let app: AppModel
    private let reference = NotebookReference(title: "One")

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

    private func create(cover: String?) async {
        await app.create(NewNotebook(title: "One", folder: "", paper: PaperChoice(), cover: cover))
        await app.close()
        await app.library.refresh()
    }

    /// What the card of the notebook shows.
    private func shown() async throws -> Cover {
        let entry = try #require(app.library.entries.first)
        guard case .ready(let cover) = await app.library.covers.cover(of: entry, isDark: false) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return cover
    }

    private var stored: String? {
        get throws {
            let data = try Data(contentsOf: folder.appending(path: "One.notetrove/notebook.json"))
            return try JSONDecoder().decode([String: Ignored].self, from: data)["cover"]?.text
        }
    }

    private struct Ignored: Decodable {
        let text: String?

        init(from decoder: any Decoder) throws {
            text = try? decoder.singleValueContainer().decode(String.self)
        }
    }

    @Test func everyCoverHasAPicture() async throws {
        let designs = CoverCatalog.collections.flatMap(\.covers)
        #expect(designs.count == 130)
        #expect(Set(designs.map(\.id)).count == designs.count)
        #expect(Set(designs.map(\.name)).count == designs.count)
        for design in designs {
            let picture = try #require(await CoverPictures.shared.picture(of: design, .small), "\(design.id)")
            #expect(picture.size.width / picture.size.height == CoverView.aspectRatio, "\(design.id)")
            #expect(design.title?.color.wholeMatch(of: /#[0-9A-F]{6}/) != nil || design.title == nil)
        }
    }

    @Test func aNewNotebookCanHaveACover() async throws {
        await create(cover: "kyoto-sakura")
        let cover = try await shown()
        #expect(cover.design?.name == "Sakura (Cherry Blossom)")
        #expect(cover.pageCount == 1)
        #expect(try stored == "kyoto-sakura")
    }

    @Test func theCoverCanBeChangedLater() async throws {
        await create(cover: nil)
        #expect(try await shown().design == nil)
        #expect(try await shown().image != nil)
        _ = try await app.library.setCover("observatory-orion", of: reference)
        #expect(try await shown().design?.id == "observatory-orion")
        #expect(try stored == "observatory-orion")
        #expect(app.library.unsent.isEmpty)
        let entry = try #require(app.library.entries.first)
        guard case .ready(let page) = await app.library.covers.firstPage(of: entry, isDark: false) else {
            Issue.record("the first page can't be read")
            return
        }
        #expect(page.image != nil)

        _ = try await app.library.setCover(nil, of: reference)
        #expect(try await shown().image != nil)
        #expect(try stored == nil)
    }

    /// The private copy on this device doesn't know about it yet.
    @Test func aCoverFromAnotherDeviceCanBeReplaced() async throws {
        await create(cover: nil)
        let other = Library(FolderLocation(folder), privateCopies: folder.appending(path: ".other"))
        let theirs = try await other.openNotebook(reference)
        var list = await theirs.copy.pageList
        list.cover = "kyoto-sakura"
        list.clock = list.clock.advanced(by: theirs.device)
        _ = try await theirs.copy.save([], pageList: list)
        _ = try await other.exchange(theirs)
        #expect(try stored == "kyoto-sakura")

        _ = try await app.library.setCover(nil, of: reference)
        #expect(try stored == nil)
    }

    @Test func aMissingFirstPageDoesNotLookEmpty() async throws {
        await create(cover: "kyoto-sakura")
        try FileManager.default.removeItem(at: folder.appending(path: "One.notetrove/pages"))
        let entry = try #require(app.library.entries.first)
        #expect(await app.library.covers.firstPage(of: entry, isDark: false).problem == "The first page is missing.")
    }

    @Test func keptVersionsAreCounted() {
        let page = PageID()
        let kept = MergeNote.keptBoth(page, copy: PageID())
        #expect(Wording.keptVersions([.combined(page)]) == nil)
        #expect(Wording.keptVersions([.combined(page), kept]) == "A page was changed on two devices.")
        #expect(Wording.keptVersions([kept, kept]) == "2 pages were changed on two devices.")
    }

    /// It can be from a newer version, or from another program.
    @Test func anUnknownCoverStaysAndTheFirstPageIsShown() async throws {
        await create(cover: "com.example.waves")
        #expect(try await shown().design == nil)
        #expect(try await shown().image != nil)
        await app.open(reference)
        await app.close()
        #expect(try stored == "com.example.waves")
    }
}
