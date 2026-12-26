import Foundation

/// The folder of the app in iCloud Drive.
nonisolated struct CloudFolder: Sendable {
    /// Stands for the iCloud account, `nil` if nobody is signed in or iCloud Drive is turned off for the app. This is
    /// quick to find out.
    let account: @Sendable () -> Data?
    /// The folder that the Files app shows, `nil` if it can't be reached. The first time can take a few seconds.
    let find: @Sendable () async -> URL?

    var isAvailable: Bool { account() != nil }

    static let system = CloudFolder(
        account: {
            guard let token = FileManager.default.ubiquityIdentityToken else { return nil }
            do {
                return try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
            } catch {
                return Data()
            }
        },
        find: {
            await Task.detached {
                // Must not be called on the main thread.
                guard let container = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { return nil }
                return prepare(container.appending(path: "Documents"))
            }.value
        }
    )

    /// What the app uses. The simulator has no iCloud account, so a debug build can use an ordinary folder instead.
    static var current: CloudFolder {
        #if DEBUG
            if UserDefaults.standard.bool(forKey: "usesLocalFolderAsCloud") {
                return local(URL.applicationSupportDirectory.appending(path: "Local iCloud Drive/Documents"))
            }
        #endif
        return system
    }

    /// An ordinary folder that behaves as if it was in iCloud Drive.
    static func local(_ url: URL, account: @escaping @Sendable () -> Data? = { Data() }) -> CloudFolder {
        CloudFolder(account: account, find: { account() == nil ? nil : prepare(url) })
    }

    /// Looks for the folder, and gives up when it takes too long. The app goes on without iCloud Drive then.
    func find(within limit: Duration) async -> URL? {
        guard isAvailable else { return nil }
        let (answers, continuation) = AsyncStream<URL?>.makeStream()
        let search = Task { continuation.yield(await find()) }
        let timer = Task {
            do {
                try await Task.sleep(for: limit)
                continuation.yield(nil)
            } catch {
                // The folder was found in time.
            }
        }
        defer {
            search.cancel()
            timer.cancel()
        }
        for await answer in answers {
            return answer
        }
        return nil
    }

    private static func prepare(_ folder: URL) -> URL? {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        } catch {
            return nil
        }
    }
}
