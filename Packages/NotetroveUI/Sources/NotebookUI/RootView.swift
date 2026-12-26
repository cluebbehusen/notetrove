public import SwiftUI

/// Everything the app shows.
public struct RootView: View {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    public init() {
        Theme.applyToNavigationBars()
    }

    public var body: some View {
        ZStack {
            LibraryView(app: app)
                .accessibilityHidden(app.session != nil)
            if let session = app.session {
                EditorView(app: app, session: session)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(Theme.opening, value: app.session == nil)
        .tint(Theme.accent)
        .alert(app.failure?.title ?? "", isPresented: hasFailure, presenting: app.failure) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            Text(failure.message)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: pauseInBackground()
            case .active: Task { await app.resume() }
            default: break
            }
        }
    }

    private var hasFailure: Binding<Bool> {
        Binding(get: { app.failure != nil }, set: { if !$0 { app.failure = nil } })
    }

    /// The system gives the app a few more seconds to save.
    private func pauseInBackground() {
        let task = BackgroundTask()
        Task {
            await app.pause()
            task.end()
        }
    }
}

/// Keeps the app running for a short time after someone has left it.
private final class BackgroundTask {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
