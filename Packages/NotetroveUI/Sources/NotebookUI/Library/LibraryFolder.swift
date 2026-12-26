import Foundation
import NotebookStore

/// Remembers which folder holds the library.
final class LibraryFolder {
    private static let bookmarkKey = "libraryBookmark"
    private static let currentNameKey = "privateCopyFolder"
    /// The folders of all libraries that were ever chosen, by path.
    private static let namesKey = "privateCopyFolders"
    private static let defaultName = "On My iPad"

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
        let privateCopies: URL

        fileprivate init(_ url: URL, isDefault: Bool, name: String) {
            self.url = url
            self.isDefault = isDefault
            privateCopies = URL.applicationSupportDirectory.appending(path: "Private Copies/\(name)")
        }
    }

    private var defaultPlace: Place {
        Place(defaultFolder, isDefault: true, name: Self.defaultName)
    }

    /// The chosen folder, or the default one if it can't be reached.
    func current() -> Place {
        guard let bookmark = store.data(forKey: Self.bookmarkKey) else { return useDefault() }
        do {
            var isStale = false
            let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
            let place = try access(url, name: store.string(forKey: Self.currentNameKey))
            if isStale { try remember(place) }
            return place
        } catch {
            // The choice stays stored, because the folder may be back the next time.
            failure = AppModel.Failure(
                title: "Your library folder can’t be reached.",
                message:
                    "Notetrove shows the notebooks on this iPad for now. You can choose the folder again in the settings."
            )
            return defaultPlace
        }
    }

    func choose(_ url: URL) throws -> Place {
        let place = try access(url, name: nil)
        try remember(place)
        return place
    }

    func useDefault() -> Place {
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
        store.removeObject(forKey: Self.bookmarkKey)
        store.removeObject(forKey: Self.currentNameKey)
        return defaultPlace
    }

    /// `name` is where the private copies of this library have been until now.
    private func access(_ url: URL, name: String?) throws -> Place {
        guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
        accessed?.stopAccessingSecurityScopedResource()
        accessed = url
        return Place(url, isDefault: false, name: privateName(for: url, known: name))
    }

    private func remember(_ place: Place) throws {
        store.set(try place.url.bookmarkData(), forKey: Self.bookmarkKey)
        store.set(place.privateCopies.lastPathComponent, forKey: Self.currentNameKey)
    }

    /// A library keeps its private copies when its folder is renamed or chosen again. They can contain changes that
    /// haven't been sent yet.
    private func privateName(for url: URL, known: String?) -> String {
        var names = store.dictionary(forKey: Self.namesKey) as? [String: String] ?? [:]
        let name = known ?? names[url.path] ?? UUID().uuidString
        names[url.path] = name
        store.set(names, forKey: Self.namesKey)
        return name
    }
}
