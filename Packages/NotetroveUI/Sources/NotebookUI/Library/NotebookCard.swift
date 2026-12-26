import NotebookStore
import SwiftUI

/// A notebook looks like its first page, because that is how people recognize it.
struct NotebookCard: View {
    let entry: LibraryModel.Entry
    let library: LibraryModel
    let open: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var cover: CoverStore.State?

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 4) {
                picture
                    .padding(.bottom, 6)
                Text(entry.reference.title)
                    .font(Theme.title(.body))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(details)
                    .font(.footnote)
                    .foregroundStyle(Theme.quietText)
            }
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.reference.title), \(details)")
        .accessibilityAddTraits(.isButton)
        .task(id: Request(entry: entry, isDark: isDark)) {
            cover = library.covers.known(entry, isDark: isDark) ?? cover
            cover = await library.covers.cover(of: entry, isDark: isDark)
        }
    }

    private struct Request: Hashable {
        let entry: LibraryModel.Entry
        let isDark: Bool
    }

    private var picture: some View {
        ZStack {
            Theme.paper
            if case .ready(let cover) = cover, let image = cover.image {
                Image(decorative: image, scale: 1)
                    .resizable()
            } else if case .unavailable = cover {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(Theme.margin)
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 5))
        .overlay {
            // On a dark desk a shadow doesn't separate a dark page.
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(.white.opacity(isDark ? 0.14 : 0), lineWidth: 1)
        }
        .shadow(color: .black.opacity(isDark ? 0 : 0.16), radius: 5, y: 2)
    }

    private var aspectRatio: CGFloat {
        if case .ready(let cover) = cover { cover.aspectRatio } else { 612 / 792 }
    }

    private var details: String {
        let date = entry.modified.formatted(.relative(presentation: .named))
        switch cover {
        case .ready(let cover): return "\(cover.pageCount == 1 ? "1 page" : "\(cover.pageCount) pages") · \(date)"
        case .unavailable(let reason): return reason
        case nil: return date
        }
    }
}
