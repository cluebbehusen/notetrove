import SwiftUI

/// The library that is shown, and a menu with the others.
struct LibrarySwitcher: View {
    let app: AppModel
    @Binding var request: LibraryRequest?
    let openFolder: () -> Void

    /// `nil` stands for the folders that were opened by themselves.
    static let places: [LibraryFolder.Kind?] = [.cloud, .device, nil]
    private var library: LibraryModel { app.library }

    var body: some View {
        Menu {
            ForEach(Self.places, id: \.self) { place in
                let choices = app.libraries(in: place)
                if !choices.isEmpty {
                    Section(place?.title ?? "Other Folders") {
                        ForEach(choices, id: \.self, content: button)
                    }
                }
            }
            Section {
                Button("New Library", systemImage: "plus") { request = .addLibrary }
                if library.place.holdsLibraries, library.isAdded {
                    Button("Rename “\(library.name)”", systemImage: "pencil") { request = .rename(library.root) }
                }
                if app.canMoveToCloud {
                    Button("Move to iCloud Drive", systemImage: "icloud.and.arrow.up") {
                        Task { await app.moveLibraryToCloud() }
                    }
                }
                Button("Open Another Folder…", systemImage: "folder", action: openFolder)
            }
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading) {
                    Text(library.name)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(library.failure == nil ? Theme.quietText : Theme.margin)
                }
                .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.quietText)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("Library, \(library.name)")
        .accessibilityValue(status)
        .accessibilityIdentifier("library")
    }

    private func button(for choice: LibraryChoice) -> some View {
        Toggle(
            choice.name,
            isOn: Binding(
                get: { choice == app.shownLibrary },
                set: { _ in Task { await app.show(choice) } }
            )
        )
    }

    private var status: String {
        if let failure = library.failure { return failure }
        let count = library.unsent.count
        let state = count == 0 ? "Up to date" : "\(count) waiting to be sent"
        return library.place.kind.isChosen ? state : "\(library.place.kind.title) · \(state)"
    }
}

extension LibraryFolder.Kind {
    var title: String {
        switch self {
        case .cloud: "iCloud Drive"
        case .device: "This iPad"
        case .chosen: "Other Folders"
        }
    }
}
