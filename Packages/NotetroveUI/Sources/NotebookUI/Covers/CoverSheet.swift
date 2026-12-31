import NotebookStore
import SwiftUI

/// Changes the cover of a notebook in the library.
struct CoverSheet: View {
    let app: AppModel
    let entry: LibraryModel.Entry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var firstPage: CoverStore.State?

    private var isDark: Bool { app.settings.showsDarkPaper(for: nil, isDark: colorScheme == .dark) }

    var body: some View {
        NavigationStack {
            CoverGallery(title: entry.reference.title, selected: selected, problem: firstPage?.problem) { cover in
                dismiss()
                Task { await app.setCover(cover, of: entry.reference) }
            } firstPage: {
                FirstPageView(state: firstPage)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
        }
        .task(id: isDark) { firstPage = await app.library.covers.firstPage(of: entry, isDark: isDark) }
    }

    /// The card has found it out before.
    private var selected: String? {
        let covers = app.library.covers
        guard case .ready(let cover) = covers.known(entry, isDark: isDark) ?? covers.known(entry, isDark: !isDark)
        else { return nil }
        return cover.design?.id
    }
}
