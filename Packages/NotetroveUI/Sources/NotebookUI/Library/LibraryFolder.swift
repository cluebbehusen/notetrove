import Foundation
import NotebookStore

/// Remembers which folder holds the library.
final class LibraryFolder {
    private static let bookmarkKey = "libraryBookmark"

    private let store: UserDefaults
    /// The folder of the app itself, which the Files app shows under On My iPad.
    private let defaultFolder = URL.documentsDirectory
    private var accessed: URL?
    private(set) var failure: AppModel.Failure?

    init(_ store: UserDefaults = .standard) {
        self.store = store
    }

    struct Place {
        let url: URL
        let isDefault: Bool

        /// Private copies belong to a library. The same notebook can be in two of them.
        var privateCopies: URL {
            let name = isDefault ? "On My iPad" : url.path.data(using: .utf8)?.base64EncodedString() ?? "Other"
            let folder = name.replacing("/", with: "_").suffix(200)
            return URL.applicationSupportDirectory.appending(path: "Private Copies/\(folder)")
        }
    }

    /// The chosen folder, or the default one if it can't be reached.
    func current() -> Place {
        guard let bookmark = store.data(forKey: Self.bookmarkKey) else { return useDefault() }
        do {
            var isStale = false
            let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
            if isStale { try remember(url) }
            return try access(url)
        } catch {
            // The choice stays stored, because the folder may be back the next time.
            failure = AppModel.Failure(
                title: "Your library folder can’t be reached.",
                message:
                    "Notetrove shows the notebooks on this iPad for now. You can choose the folder again in the settings."
            )
            return Place(url: defaultFolder, isDefault: true)
        }
    }

    func choose(_ url: URL) throws -> Place {
        let place = try access(url)
        try remember(url)
        return place
    }

    func useDefault() -> Place {
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
        store.removeObject(forKey: Self.bookmarkKey)
        return Place(url: defaultFolder, isDefault: true)
    }

    private func access(_ url: URL) throws -> Place {
        guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
        accessed?.stopAccessingSecurityScopedResource()
        accessed = url
        return Place(url: url, isDefault: false)
    }

    private func remember(_ url: URL) throws {
        store.set(try url.bookmarkData(), forKey: Self.bookmarkKey)
    }
}
