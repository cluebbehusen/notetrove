import Foundation
import Synchronization

/// Reports changes that others make in a folder.
///
/// The system lets other programs wait for a registered presenter. It therefore must not stay registered while the app
/// is in the background, where it can't answer.
final class FolderPresenter: NSObject, NSFilePresenter, Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let listeners = Mutex<[UUID: AsyncStream<URL>.Continuation]>([:])
    private let isRegistered = Mutex(false)

    init(_ url: URL) {
        presentedItemURL = url
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
    }

    deinit {
        for listener in listeners.withLock({ $0 }).values {
            listener.finish()
        }
    }

    /// A new stream for each listener, because the elements of one stream would be divided among them.
    var changes: AsyncStream<URL> {
        let (stream, continuation) = AsyncStream<URL>.makeStream(bufferingPolicy: .bufferingNewest(64))
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.listeners.withLock { $0[id] = nil }
        }
        listeners.withLock { $0[id] = continuation }
        return stream
    }

    private func report(_ url: URL) {
        for listener in listeners.withLock({ $0 }).values {
            listener.yield(url)
        }
    }

    func start() {
        isRegistered.withLock { isRegistered in
            guard !isRegistered else { return }
            NSFileCoordinator.addFilePresenter(self)
            isRegistered = true
        }
    }

    func stop() {
        isRegistered.withLock { isRegistered in
            guard isRegistered else { return }
            NSFileCoordinator.removeFilePresenter(self)
            isRegistered = false
        }
    }

    func presentedItemDidChange() {
        presentedItemURL.map(report)
    }

    func presentedSubitemDidAppear(at url: URL) {
        report(url)
    }

    func presentedSubitemDidChange(at url: URL) {
        report(url)
    }

    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) {
        report(oldURL)
        report(newURL)
    }

    func presentedSubitem(at url: URL, didGain version: NSFileVersion) {
        report(url)
    }
}
