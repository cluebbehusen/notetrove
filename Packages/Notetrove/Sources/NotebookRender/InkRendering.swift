import Dispatch

/// Runs everything that makes PencilKit draw, one call at a time and on a thread of its own.
///
/// While PencilKit draws, it holds a queue and waits for a texture, which is loaded on the shared threads of the system.
/// If enough of those threads are waiting for the same queue, neither ever finishes and the app hangs.
@globalActor
public actor InkRendering {
    public static let shared = InkRendering()

    private let queue = DispatchSerialQueue(label: "Notetrove ink", qos: .userInitiated)

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }
}
