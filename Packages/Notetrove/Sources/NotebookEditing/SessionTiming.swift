extension NotebookSession {
    /// When a notebook is saved and exchanged.
    public struct Timing: Sendable {
        /// How long to wait for further changes before saving.
        var pause = Duration.seconds(1)
        /// How long to wait at most while someone keeps writing.
        var longestWait = Duration.seconds(5)
        var exchangeInterval = Duration.seconds(12)

        public init() {}
    }
}
