import Foundation

/// Waits for other programs that use the same files, and tells them about changes.
///
/// Waiting can take long, for example while a file is downloaded, so it happens on threads of its own.
struct FileCoordination: Sendable {
    private static let queue = DispatchQueue(label: "Notetrove file coordination", attributes: .concurrent)

    /// Isn't told about changes that are made through this value.
    let presenter: FolderPresenter?

    func read<Value: Sendable>(
        _ url: URL,
        _ body: @escaping @Sendable (URL) throws -> Value
    ) async throws(FileError) -> Value {
        try await run(url) { coordinator, error, access in
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: error, byAccessor: access)
        } body: {
            try body($0)
        }
    }

    func write<Value: Sendable>(
        _ url: URL,
        options: NSFileCoordinator.WritingOptions = [],
        _ body: @escaping @Sendable (URL) throws -> Value
    ) async throws(FileError) -> Value {
        try await run(url) { coordinator, error, access in
            coordinator.coordinate(writingItemAt: url, options: options, error: error, byAccessor: access)
        } body: {
            try body($0)
        }
    }

    /// Runs something that can take long and asks for access by itself.
    func withoutAccess<Value: Sendable>(
        to url: URL,
        _ body: @escaping @Sendable () throws -> Value
    ) async throws(FileError) -> Value {
        let result = await withCheckedContinuation { continuation in
            Self.queue.async {
                continuation.resume(returning: Result { try body() })
            }
        }
        return try result.mapError { FileError($0, name: url.lastPathComponent) }.get()
    }

    private func run<Value: Sendable>(
        _ url: URL,
        coordinate: @escaping @Sendable (NSFileCoordinator, NSErrorPointer, (URL) -> Void) -> Void,
        body: @escaping @Sendable (URL) throws -> Value
    ) async throws(FileError) -> Value {
        let presenter = presenter
        let result: Result<Value, FileError> = await withCheckedContinuation { continuation in
            Self.queue.async {
                var result: Result<Value, FileError>?
                var error: NSError?
                coordinate(NSFileCoordinator(filePresenter: presenter), &error) { url in
                    result = Result { try body(url) }.mapError { FileError($0, name: url.lastPathComponent) }
                }
                let failure = FileError(error ?? CocoaError(.fileReadUnknown), name: url.lastPathComponent)
                continuation.resume(returning: result ?? .failure(failure))
            }
        }
        return try result.get()
    }
}
