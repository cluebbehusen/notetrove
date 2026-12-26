import Foundation
import NotebookStore

/// Hears about notebooks in iCloud Drive that other devices have added or changed.
///
/// A folder doesn't always report files that haven't been downloaded yet.
final class CloudQuery {
    private let query = NSMetadataQuery()
    private var observers: [any NSObjectProtocol] = []
    private var requested: Set<URL> = []

    init() {
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(
            format: "%K ENDSWITH %@",
            NSMetadataItemFSNameKey,
            "." + NotebookReference.fileExtension
        )
        // An upload changes its progress all the time.
        query.notificationBatchingInterval = 2
    }

    /// The places of notebooks that have changed. The first element is empty and says that all of them are known.
    var changes: AsyncStream<[URL]> {
        let (stream, continuation) = AsyncStream<[URL]>.makeStream()
        let names: [Notification.Name] = [.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) {
                [weak self] notification in
                MainActor.assumeIsolated { self?.requestNew() }
                continuation.yield(Self.places(in: notification))
            }
        }
        query.start()
        continuation.onTermination = { _ in
            Task { @MainActor in self.stop() }
        }
        return stream
    }

    /// A notebook from another device can be known here before the folder contains anything of it. Asking for the
    /// download brings it into the folder, and the query reports it again.
    private func requestNew() {
        query.disableUpdates()
        defer { query.enableUpdates() }
        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL, !requested.contains(url),
                !FileManager.default.fileExists(atPath: url.path)
            else { continue }
            do {
                try FileManager.default.startDownloadingUbiquitousItem(at: url)
                requested.insert(url)
            } catch {
                // The next report asks again.
            }
        }
    }

    private func stop() {
        query.stop()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
    }

    private nonisolated static func places(in notification: Notification) -> [URL] {
        let keys = [
            NSMetadataQueryUpdateAddedItemsKey, NSMetadataQueryUpdateChangedItemsKey,
            NSMetadataQueryUpdateRemovedItemsKey,
        ]
        return keys.flatMap { notification.userInfo?[$0] as? [NSMetadataItem] ?? [] }
            .compactMap { $0.value(forAttribute: NSMetadataItemURLKey) as? URL }
    }
}
