public import SwiftUI

/// Everything the app shows.
public struct RootView: View {
    @State private var app: AppModel?
    @State private var isSlow = false

    public init() {
        Theme.applyToNavigationBars()
    }

    public var body: some View {
        if let app {
            MainView(app: app)
        } else {
            ZStack {
                Theme.desk.ignoresSafeArea()
                if isSlow { ProgressView("Looking for iCloud Drive…") }
            }
            .task { app = await AppModel.start() }
            .task {
                do {
                    try await Task.sleep(for: .seconds(1))
                    isSlow = true
                } catch {
                    // The library was found in time.
                }
            }
        }
    }
}

private struct MainView: View {
    @Bindable var app: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            LibraryView(app: app)
                .accessibilityHidden(app.session != nil)
            if let session = app.session {
                EditorView(app: app, session: session)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            if let move = app.move { MoveProgressView(move: move) }
        }
        .animation(Theme.opening, value: app.session == nil)
        .tint(Theme.accent)
        .sheet(isPresented: $app.isShowingTutorial, onDismiss: { app.settings.hasSeenTutorial = true }) {
            TutorialView()
        }
        .alert(app.failure?.title ?? "", isPresented: hasFailure, presenting: app.failure) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            Text(failure.message)
        }
        .alert("Keep your notebooks in iCloud Drive?", isPresented: isOfferingCloud) {
            Button("Move to iCloud Drive") { Task { await app.useCloud(movingNotebooks: true) } }
            Button("Keep on This iPad", role: .cancel) { app.keepOnDevice() }
        } message: {
            Text("They will sync with your other devices.")
        }
        .task { await app.finishMoving() }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSUbiquityIdentityDidChange) {
                await app.updateLibrary()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: pauseInBackground()
            case .active: Task { await app.resume() }
            default: break
            }
        }
    }

    /// Nothing else can appear before someone has closed the tutorial.
    private var isOfferingCloud: Binding<Bool> {
        Binding(get: { app.isOfferingCloud && app.settings.hasSeenTutorial }, set: { app.isOfferingCloud = $0 })
    }

    private var hasFailure: Binding<Bool> {
        Binding(get: { app.failure != nil && app.settings.hasSeenTutorial }, set: { if !$0 { app.failure = nil } })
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

/// Covers everything while notebooks are moved, because none of them can be opened then.
private struct MoveProgressView: View {
    let move: AppModel.Move

    var body: some View {
        ZStack {
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture {}
            VStack(alignment: .leading, spacing: 12) {
                Text("Moving notebooks to iCloud Drive")
                    .font(.headline)
                ProgressView(value: Double(move.done), total: Double(max(move.total, 1)))
                Text("\(move.done) of \(move.total)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.quietText)
            }
            .padding(24)
            .frame(maxWidth: 360)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .padding()
            .accessibilityElement(children: .combine)
        }
    }
}
