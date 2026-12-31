import CoreGraphics
import Foundation
import NotebookFormat
import NotebookRender
import NotebookStore

/// A notebook as the library shows it: its cover or its first page, and how many pages there are.
struct Cover {
    /// `nil` if the first page is shown.
    var design: CoverDesign?
    let image: CGImage?
    /// Why there is no image, `nil` if the notebook has no pages.
    var problem: String?
    let pageCount: Int
    let aspectRatio: CGFloat
}

/// Draws first pages, and keeps them for as long as the notebooks don't change.
final class CoverStore {
    enum State {
        case ready(Cover)
        /// Why there is nothing to see.
        case unavailable(String)
    }

    private struct Key: Hashable {
        let entry: LibraryModel.Entry
        let isDark: Bool
    }

    private nonisolated static let pixelWidth: CGFloat = 480

    private let library: Library
    private var known: [Key: State] = [:]

    init(_ library: Library) {
        self.library = library
    }

    func known(_ entry: LibraryModel.Entry, isDark: Bool) -> State? {
        known[Key(entry: entry, isDark: isDark)]
    }

    func cover(of entry: LibraryModel.Entry, isDark: Bool) async -> State {
        let key = Key(entry: entry, isDark: isDark)
        if let state = known[key] { return state }
        let state: State
        do {
            let preview = try await library.preview(of: entry.reference) { CoverCatalog.design($0.cover) == nil }
            state = .ready(await Self.draw(preview, isDark: isDark))
        } catch {
            state = .unavailable(Wording.explanation(of: error))
        }
        for old in known.keys where old.entry.reference == entry.reference && old.entry != entry {
            known[old] = nil
        }
        known[key] = state
        return state
    }

    /// The first page, also if the notebook has a cover.
    func firstPage(of entry: LibraryModel.Entry, isDark: Bool) async -> State {
        do {
            var preview = try await library.preview(of: entry.reference)
            preview.pageList.cover = nil
            return .ready(await Self.draw(preview, isDark: isDark))
        } catch {
            return .unavailable(Wording.explanation(of: error))
        }
    }

    @InkRendering
    private static func draw(_ preview: NotebookPreview, isDark: Bool) -> Cover {
        if let design = CoverCatalog.design(preview.pageList.cover) {
            return Cover(
                design: design,
                image: nil,
                pageCount: preview.pageList.pages.count,
                aspectRatio: CoverView.aspectRatio
            )
        }
        guard case .ready(let page)? = preview.firstPage else {
            return Cover(
                image: nil,
                problem: preview.firstPage.flatMap(Wording.explanation),
                pageCount: preview.pageList.pages.count,
                aspectRatio: 612 / 792
            )
        }
        let picture = PagePicture(page.contents)
        let image = picture.image(
            of: CGRect(origin: .zero, size: picture.size),
            scale: pixelWidth / picture.size.width,
            isDark: isDark && !preview.pageList.isAlwaysLight
        )
        return Cover(
            image: image,
            pageCount: preview.pageList.pages.count,
            aspectRatio: picture.size.width / picture.size.height
        )
    }
}
