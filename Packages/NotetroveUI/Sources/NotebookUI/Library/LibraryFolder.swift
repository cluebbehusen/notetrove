import Foundation
import NotebookStore

/// Remembers which folder holds the library.
final class LibraryFolder {
    private static let currentKey = "currentLibrary"
    private static let librariesKey = "libraries"
    private static let defaultName = "On My iPad"

    /// A folder that was chosen as the library at some time. The bookmark finds it even if it was renamed since.
    private struct KnownLibrary: Codable {
        var bookmark: Data
        /// The folder with its private copies. They can contain changes that haven't been sent yet.
        let name: String
    }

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
        guard let name = store.string(forKey: Self.currentKey), let known = libraries.first(where: { $0.name == name })
        else { return useDefault() }
        do {
            let url = try Self.resolve(known.bookmark)
            let place = try access(url, name: name)
            try remember(place)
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
        let place = try access(url, name: knownName(of: url) ?? UUID().uuidString)
        try remember(place)
        return place
    }

    func useDefault() -> Place {
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
        store.removeObject(forKey: Self.currentKey)
        return defaultPlace
    }

    private func access(_ url: URL, name: String) throws -> Place {
        guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
        accessed?.stopAccessingSecurityScopedResource()
        accessed = url
        return Place(url, isDefault: false, name: name)
    }

    // MARK: Known libraries

    private var libraries: [KnownLibrary] {
        guard let data = store.data(forKey: Self.librariesKey) else { return [] }
        do {
            return try JSONDecoder().decode([KnownLibrary].self, from: data)
        } catch {
            return []
        }
    }

    private func remember(_ place: Place) throws {
        let name = place.privateCopies.lastPathComponent
        let new = KnownLibrary(bookmark: try place.url.bookmarkData(), name: name)
        let others = libraries.filter { $0.name != name }
        store.set(try JSONEncoder().encode(others + [new]), forKey: Self.librariesKey)
        store.set(name, forKey: Self.currentKey)
    }

    private func knownName(of url: URL) -> String? {
        let path = url.resolvingSymlinksInPath().path
        return libraries.first { library in
            do {
                return try Self.resolve(library.bookmark).resolvingSymlinksInPath().path == path
            } catch {
                // It is out of reach, so it isn't the one that was just chosen.
                return false
            }
        }?.name
    }

    private static func resolve(_ bookmark: Data) throws -> URL {
        var isStale = false
        return try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
    }
}
