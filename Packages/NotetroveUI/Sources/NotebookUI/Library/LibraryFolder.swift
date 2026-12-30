import Foundation
import NotebookStore

/// Remembers in which place the library is, and which one was shown there.
///
/// A place holds libraries, and each of its folders is one. A folder that someone has chosen is a single library.
final class LibraryFolder {
    private static let currentKey = "currentLibrary"
    private static let librariesKey = "libraries"
    private static let movingKey = "libraryMovingToCloud"
    private static let shownKey = "shownLibraries"
    private static let longestSearch = Duration.seconds(10)
    /// The names of the two places that the app has by itself, for the choice and for their private copies.
    private static let cloudName = "iCloud Drive"
    private static let deviceName = "On My iPad"

    /// A folder that was chosen as the library at some time. The bookmark finds it even if it was renamed since.
    private struct KnownLibrary: Codable {
        var bookmark: Data
        /// The folder with its private copies. They can contain changes that haven't been sent yet.
        let name: String
    }

    enum Kind: Hashable {
        case cloud, device
        /// Has the name of the folder with its private copies.
        case chosen(String)

        var isChosen: Bool { if case .chosen = self { true } else { false } }
    }

    private struct Move: Codable {
        let account: Data
        let library: String
    }

    struct Place {
        let url: URL
        let kind: Kind
        /// Private copies belong to a place. The same notebook can be in two of them.
        let privateCopies: URL

        /// The app remembers the place under this name.
        var name: String { privateCopies.lastPathComponent }
        /// Whether each folder in it is a library.
        var holdsLibraries: Bool { !kind.isChosen }
    }

    let cloud: CloudFolder
    private let store: UserDefaults
    /// The folder of the app itself, which the Files app shows under On My iPad.
    private let deviceFolder: URL
    private let privateCopies: URL
    /// The chosen folders that the app may use at the moment. Several can be in use while notebooks are moved.
    private var accessed: [Kind: URL] = [:]
    private(set) var failure: AppModel.Failure?

    init(
        _ store: UserDefaults = .standard,
        cloud: CloudFolder = .current,
        deviceFolder: URL = .documentsDirectory,
        privateCopies: URL = .applicationSupportDirectory.appending(path: "Private Copies")
    ) {
        self.store = store
        self.cloud = cloud
        self.deviceFolder = deviceFolder
        self.privateCopies = privateCopies
    }

    private func place(_ url: URL, _ kind: Kind, name: String) -> Place {
        Place(url: url, kind: kind, privateCopies: privateCopies.appending(path: name))
    }

    /// The folder of the app on this iPad. It is always there.
    var devicePlace: Place {
        place(deviceFolder, .device, name: Self.deviceName)
    }

    private func cloudPlace() async -> Place? {
        await cloud.find(within: Self.longestSearch).map { place($0, .cloud, name: Self.cloudName) }
    }

    /// The chosen folder. Until someone chooses, it is iCloud Drive if there is one and this iPad has no notebooks.
    func current() async -> Place {
        failure = nil
        switch store.string(forKey: Self.currentKey) {
        case Self.deviceName: return devicePlace
        case Self.cloudName:
            if let place = await cloudPlace() { return place }
            failure = AppModel.Failure(
                title: "iCloud Drive is not available.",
                message: "Showing the notebooks on this iPad."
            )
            return devicePlace
        case nil:
            guard await notebooksOnDevice() == 0, let place = await cloudPlace() else { return devicePlace }
            store.set(Self.cloudName, forKey: Self.currentKey)
            return place
        case let name?: return chosenPlace(name)
        }
    }

    /// Whether iCloud Drive was turned on or off since the place was found.
    func isOutdated(_ place: Place) async -> Bool {
        switch store.string(forKey: Self.currentKey) {
        case Self.cloudName: return (place.kind == .cloud) != cloud.isAvailable
        case nil:
            guard place.kind == .device, cloud.isAvailable else { return false }
            return await notebooksOnDevice() == 0
        default: return false
        }
    }

    /// The library on this iPad that someone has asked to move, until every notebook in it has been tried. The app can have
    /// been ended in the middle. With another iCloud account, it doesn't go on by itself.
    var movingToCloud: String? {
        get {
            guard let move: Move = stored(Self.movingKey), move.account == cloud.account() else { return nil }
            return move.library
        }
        set {
            guard let newValue, let account = cloud.account() else { return store.removeObject(forKey: Self.movingKey) }
            save(Move(account: account, library: newValue), as: Self.movingKey)
        }
    }

    // MARK: Libraries in a place

    /// The library that someone has used last in a place. It may be gone.
    func shownLibrary(in place: Place) -> String? {
        let shown: [String: String]? = stored(Self.shownKey)
        return shown?[place.name]
    }

    func remember(_ library: String, in place: Place) {
        var shown: [String: String] = stored(Self.shownKey) ?? [:]
        shown[place.name] = library
        save(shown, as: Self.shownKey)
    }

    /// The names of the libraries in a place, `nil` if it can't be read at the moment.
    func libraries(in kind: Kind) async -> [String]? {
        guard let place = await place(kind) else { return nil }
        do {
            let items = try await FolderLocation(place.url).items(in: "")
            let names = items.compactMap { if case .folder(let path) = $0 { path } else { nil } }
            // Notebooks outside of a library could not be reached otherwise.
            return names.isEmpty && !items.isEmpty ? [LibraryModel.firstName] : names
        } catch {
            return nil
        }
    }

    /// The folders that someone has opened at some time and that can still be found.
    var chosenFolders: [(kind: Kind, name: String)] {
        libraries.compactMap { library in
            do {
                return (.chosen(library.name), try Self.resolve(library.bookmark).lastPathComponent)
            } catch {
                return nil
            }
        }
    }

    /// `nil` if the place can't be found at the moment.
    func place(_ kind: Kind) async -> Place? {
        switch kind {
        case .cloud: return await cloudPlace()
        case .device: return devicePlace
        case .chosen(let name):
            do {
                return try open(name)
            } catch {
                return nil
            }
        }
    }

    /// Counts hidden files, too. `nil` if a folder can't be read, because there could be files in it.
    func filesOnDevice(in library: String) async -> Int? {
        await Self.count(in: deviceFolder.appending(path: library), options: []) { !$0.hasDirectoryPath }
    }

    /// `nil` if a folder can't be read, because there could be notebooks in it.
    func notebooksOnDevice() async -> Int? {
        // The trash is a hidden folder.
        await Self.count(in: deviceFolder, options: .skipsHiddenFiles) {
            $0.pathExtension == NotebookReference.fileExtension
        }
    }

    @concurrent
    private static func count(
        in folder: URL,
        options: FileManager.DirectoryEnumerationOptions,
        _ isCounted: @Sendable (URL) -> Bool
    ) async -> Int? {
        var isComplete = true
        let files = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: nil,
            options: options
        ) { _, _ in
            isComplete = false
            return false
        }
        guard let files else { return nil }
        var count = 0
        while let url = files.nextObject() as? URL {
            guard isCounted(url) else { continue }
            count += 1
            files.skipDescendants()
        }
        return isComplete ? count : nil
    }

    // MARK: Choosing

    /// Shows this place from now on, also after a new start.
    func use(_ place: Place) {
        store.set(place.name, forKey: Self.currentKey)
    }

    func choose(_ url: URL) throws -> Place {
        let place = try access(url, name: knownName(of: url) ?? UUID().uuidString)
        use(place)
        return place
    }

    // MARK: Chosen folders

    private func chosenPlace(_ name: String) -> Place {
        do {
            return try open(name)
        } catch {
            // The choice stays stored, because the folder may be back the next time.
            failure = AppModel.Failure(
                title: "Your library folder is not available.",
                message: "Showing the notebooks on this iPad."
            )
            return devicePlace
        }
    }

    /// Finds a folder that was chosen before.
    private func open(_ name: String) throws -> Place {
        guard let known = libraries.first(where: { $0.name == name }) else { throw CocoaError(.fileNoSuchFile) }
        return try access(Self.resolve(known.bookmark), name: name)
    }

    private func access(_ url: URL, name: String) throws -> Place {
        let place = place(url, .chosen(name), name: name)
        guard accessed[place.kind] != url else { return place }
        guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
        accessed[place.kind]?.stopAccessingSecurityScopedResource()
        accessed[place.kind] = url
        try remember(place)
        return place
    }

    private var libraries: [KnownLibrary] { stored(Self.librariesKey) ?? [] }

    private func remember(_ place: Place) throws {
        let new = KnownLibrary(bookmark: try place.url.bookmarkData(), name: place.name)
        let others = libraries.filter { $0.name != place.name }
        save(others + [new], as: Self.librariesKey)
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

    // MARK: Storing

    private func stored<Value: Decodable>(_ key: String) -> Value? {
        guard let data = store.data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            return nil
        }
    }

    private func save(_ value: some Encodable, as key: String) {
        do {
            store.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            assertionFailure("texts and data can always be written: \(error)")
        }
    }
}
