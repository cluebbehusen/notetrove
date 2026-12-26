import Foundation
import Synchronization

/// Reports changes that others make in a folder.
///
/// The system lets other programs wait for a registered presenter. It therefore must not stay registered while the app
/// is in the background, where it can't answer.
final class FolderPresenter: NSObject, NSFilePresenter, Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    let changes: AsyncStream<URL>
    private let continuation: AsyncStream<URL>.Continuation
    private let isRegistered = Mutex(false)

    init(_ url: URL) {
        presentedItemURL = url
        (changes, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(64))
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
    }

    deinit {
        continuation.finish()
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
        presentedItemURL.map { _ = continuation.yield($0) }
    }

    func presentedSubitemDidAppear(at url: URL) {
        continuation.yield(url)
    }

    func presentedSubitemDidChange(at url: URL) {
        continuation.yield(url)
    }

    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) {
        continuation.yield(oldURL)
        continuation.yield(newURL)
    }

    func presentedSubitem(at url: URL, didGain version: NSFileVersion) {
        continuation.yield(url)
    }
}
