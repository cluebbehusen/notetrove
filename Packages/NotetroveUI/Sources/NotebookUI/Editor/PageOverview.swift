import NotebookEditing
import NotebookFormat
import NotebookRender
import NotebookStore
import SwiftUI

/// All pages of a notebook, to find, move, and delete them.
struct PageOverview: View {
    let session: NotebookSession
    let currentPage: Int
    let isDark: Bool
    let show: (PageID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 120, maximum: 170), spacing: 20, alignment: .bottom)],
                        spacing: 22
                    ) {
                        ForEach(Array(session.pageList.pages.enumerated()), id: \.element) { index, page in
                            item(page, at: index)
                        }
                    }
                    .padding(20)
                }
                .onAppear {
                    guard session.pageList.pages.indices.contains(currentPage - 1) else { return }
                    proxy.scrollTo(session.pageList.pages[currentPage - 1], anchor: .center)
                }
            }
            .background(Theme.desk)
            .navigationTitle("Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .confirm) { dismiss() }
                        .tint(Theme.filledAccent)
                }
            }
        }
    }

    private func item(_ page: PageID, at index: Int) -> some View {
        Button {
            show(page)
            dismiss()
        } label: {
            VStack(spacing: 6) {
                PageThumbnail(session: session, page: page, isDark: isDark)
                    .overlay {
                        if index + 1 == currentPage {
                            RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.accent, lineWidth: 2.5)
                        }
                    }
                Text("\(index + 1)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.quietText)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Page \(index + 1)")
        .draggable(page.description)
        .dropDestination(for: String.self) { items, _ in
            guard let moved = items.first.flatMap(PageID.init), moved != page else { return false }
            return session.perform(.movePage(moved, index: index))
        }
        .contextMenu {
            Button("Move Up", systemImage: "arrow.up") { session.perform(.movePage(page, index: index - 1)) }
                .disabled(index == 0)
            Button("Move Down", systemImage: "arrow.down") { session.perform(.movePage(page, index: index + 1)) }
                .disabled(index + 1 == session.pageList.pages.count)
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task {
                    await session.load(page)
                    session.perform(.deletePage(page))
                }
            }
            .disabled(session.pageList.pages.count == 1)
        }
    }
}

private struct PageThumbnail: View {
    let session: NotebookSession
    let page: PageID
    let isDark: Bool
    @State private var image: CGImage?
    /// Whether there is something on this page that can't be shown.
    @State private var isUnavailable = false
    @State private var aspectRatio: CGFloat = 612 / 792

    var body: some View {
        ZStack {
            Theme.paper
            if let image {
                Image(decorative: image, scale: 1).resizable()
            } else if isUnavailable {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title3)
                    .foregroundStyle(Theme.margin)
                    .accessibilityLabel("This page cannot be shown.")
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 5))
        .shadow(color: .black.opacity(isDark ? 0 : 0.14), radius: 4, y: 1)
        .task(id: Request(page: page, revision: session.pages[page]?.loaded?.revision, isDark: isDark)) {
            guard let contents = await session.preview(of: page).loaded?.contents else {
                image = nil
                isUnavailable = true
                return
            }
            isUnavailable = false
            aspectRatio = contents.width / contents.height
            image = await Self.draw(contents, isDark: isDark)
        }
    }

    private struct Request: Hashable {
        let page: PageID
        let revision: Int?
        let isDark: Bool
    }

    @InkRendering
    private static func draw(_ contents: PageContents, isDark: Bool) -> CGImage? {
        let picture = PagePicture(contents)
        return picture.image(
            of: CGRect(origin: .zero, size: picture.size),
            scale: 320 / picture.size.width,
            isDark: isDark
        )
    }
}
