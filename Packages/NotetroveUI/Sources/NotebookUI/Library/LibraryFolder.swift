import Foundation
import NotebookStore

/// Remembers which folder holds the library.
final class LibraryFolder {
    private static let currentKey = "currentLibrary"
    private static let librariesKey = "libraries"
    private static let movingKey = "movesNotebooksToCloud"
    private static let longestSearch = Duration.seconds(10)
    /// The names of the two libraries that the app has by itself, for the choice and for their private copies.
    private static let cloudName = "iCloud Drive"
    private static let deviceName = "On My iPad"

    /// A folder that was chosen as the library at some time. The bookmark finds it even if it was renamed since.
    private struct KnownLibrary: Codable {
        var bookmark: Data
        /// The folder with its private copies. They can contain changes that haven't been sent yet.
        let name: String
    }

    enum Kind {
        case cloud, device, chosen
    }

    struct Place {
        let url: URL
        let kind: Kind
        /// Private copies belong to a library. The same notebook can be in two of them.
        let privateCopies: URL
    }

    let cloud: CloudFolder
    private let store: UserDefaults
    /// The folder of the app itself, which the Files app shows under On My iPad.
    private let deviceFolder: URL
    private let privateCopies: URL
    private var accessed: URL?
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
                title: "iCloud Drive can’t be reached.",
                message:
                    "Notetrove shows the notebooks on this iPad for now. Turn on iCloud Drive for Notetrove in the iPad’s settings to see the others again."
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

    /// Whether someone has asked to move the notebooks on this iPad, and not all of them have been tried yet. The app can
    /// have been ended in the middle. With another iCloud account, it doesn't go on by itself.
    var isMovingToCloud: Bool {
        get { store.data(forKey: Self.movingKey).map { $0 == cloud.account() } ?? false }
        set { store.set(newValue ? cloud.account() : nil, forKey: Self.movingKey) }
    }

    /// Whether nobody has decided yet, although there are notebooks that could be in iCloud Drive.
    func canOfferCloud() async -> Bool {
        guard store.string(forKey: Self.currentKey) == nil, cloud.isAvailable else { return false }
        return await notebooksOnDevice() ?? 0 > 0
    }

    /// `nil` if a folder can't be read, because there could be notebooks in it.
    func notebooksOnDevice() async -> Int? {
        await Self.countNotebooks(in: deviceFolder)
    }

    @concurrent
    private static func countNotebooks(in folder: URL) async -> Int? {
        var isComplete = true
        // The trash is a hidden folder.
        let files = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles
        ) { _, _ in
            isComplete = false
            return false
        }
        guard let files else { return nil }
        var count = 0
        while let url = files.nextObject() as? URL {
            guard url.pathExtension == NotebookReference.fileExtension else { continue }
            count += 1
            files.skipDescendants()
        }
        return isComplete ? count : nil
    }

    // MARK: Choosing

    /// `nil` if iCloud Drive can't be reached.
    func useCloud() async -> Place? {
        guard let place = await cloudPlace() else { return nil }
        stopAccessing()
        store.set(Self.cloudName, forKey: Self.currentKey)
        return place
    }

    func useDevice() -> Place {
        stopAccessing()
        store.set(Self.deviceName, forKey: Self.currentKey)
        return devicePlace
    }

    func choose(_ url: URL) throws -> Place {
        let place = try access(url, name: knownName(of: url) ?? UUID().uuidString)
        try remember(place)
        return place
    }

    private func stopAccessing() {
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
    }

    // MARK: Chosen folders

    private func chosenPlace(_ name: String) -> Place {
        do {
            guard let known = libraries.first(where: { $0.name == name }) else { throw CocoaError(.fileNoSuchFile) }
            let place = try access(Self.resolve(known.bookmark), name: name)
            try remember(place)
            return place
        } catch {
            // The choice stays stored, because the folder may be back the next time.
            failure = AppModel.Failure(
                title: "Your library folder can’t be reached.",
                message:
                    "Notetrove shows the notebooks on this iPad for now. You can choose the folder again in the settings."
            )
            return devicePlace
        }
    }

    private func access(_ url: URL, name: String) throws -> Place {
        guard url.startAccessingSecurityScopedResource() else { throw CocoaError(.fileReadNoPermission) }
        accessed?.stopAccessingSecurityScopedResource()
        accessed = url
        return place(url, .chosen, name: name)
    }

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
