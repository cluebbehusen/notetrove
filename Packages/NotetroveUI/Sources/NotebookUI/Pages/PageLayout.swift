import CoreGraphics
import NotebookFormat

/// Where the pages of a notebook are, below each other and centered.
///
/// One unit is one point of a page of the usual width. Wider pages are shown smaller, so that a single wide page doesn't
/// make all the others narrow.
struct PageLayout: Equatable {
    struct Place: Equatable {
        let frame: CGRect
        /// How large one point of the page is.
        let scale: CGFloat

        /// The position of a point of the page among all pages.
        func contentPoint(_ point: CGPoint) -> CGPoint {
            CGPoint(x: frame.minX + point.x * scale, y: frame.minY + point.y * scale)
        }

        /// The same place with coordinates that begin at a point of the page.
        func beginning(at origin: CGPoint) -> Place {
            Place(frame: CGRect(origin: contentPoint(origin), size: .zero), scale: scale)
        }
    }

    static let gap: CGFloat = 14
    /// Room for the toolbar above and for scrolling past the end below.
    static let margin: CGFloat = 14
    /// The size of a page that hasn't been loaded yet.
    static let usualSize = CGSize(width: 612, height: 792)

    let size: CGSize
    private(set) var places: [Place] = []

    init(_ sizes: [CGSize]) {
        let width = Self.mostCommonWidth(of: sizes)
        var y = Self.margin
        for size in sizes {
            let scale = min(width / size.width, 1)
            let scaled = CGSize(width: size.width * scale, height: size.height * scale)
            let frame = CGRect(origin: CGPoint(x: (width - scaled.width) / 2, y: y), size: scaled)
            places.append(Place(frame: frame, scale: scale))
            y += scaled.height + Self.gap
        }
        size = CGSize(width: width, height: y - Self.gap + Self.margin)
    }

    private static func mostCommonWidth(of sizes: [CGSize]) -> CGFloat {
        let counts = sizes.reduce(into: [:]) { $0[$1.width, default: 0] += 1 }
        let most = counts.max { ($0.value, -$0.key) < ($1.value, -$1.key) }
        return most?.key ?? usualSize.width
    }

    /// The pages that can be seen in a part of the content.
    func pages(in rect: CGRect) -> Range<Int> {
        let first = places.firstIndex { $0.frame.maxY > rect.minY } ?? places.count
        let end = places[first...].firstIndex { $0.frame.minY >= rect.maxY } ?? places.count
        return first..<end
    }

    /// The page at a point, or the nearest one above or below.
    func page(at point: CGPoint) -> Int? {
        places.indices.min { distance(from: point, to: $0) < distance(from: point, to: $1) }
    }

    private func distance(from point: CGPoint, to index: Int) -> CGFloat {
        max(places[index].frame.minY - point.y, point.y - places[index].frame.maxY, 0)
    }
}
