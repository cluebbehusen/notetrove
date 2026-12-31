import CoreGraphics
import NotebookFormat
import NotebookGeometry
import NotebookRender

/// Where the pages of a notebook are, below each other and centered.
///
/// One unit is one point of a page of the usual width. Wider pages are shown smaller, so that a single wide page doesn't
/// make all the others narrow. A canvas is always as wide as the other pages.
nonisolated struct PageLayout: Equatable {
    /// The part of a page that is shown, in its own coordinates.
    struct Region: Equatable {
        let rect: CGRect
        var isCanvas = false

        init(size: CGSize) {
            rect = CGRect(origin: .zero, size: size)
        }

        init(of contents: PageContents) {
            self =
                contents.isCanvas
                ? Region(canvasWith: contents.extent.map { CGRect($0) })
                : Region(size: CGSize(width: contents.width, height: contents.height))
        }

        /// Everything on a canvas, with some room around it. An empty one is as wide as a page.
        init(canvasWith extent: CGRect?) {
            let extent = extent ?? CGRect(x: 0, y: 0, width: 0, height: 0)
            let width = max(extent.width + 2 * PageLayout.canvasMargin, PageLayout.usualSize.width)
            let height = min(max(extent.height + 2 * PageLayout.canvasMargin, width * 0.4), width * 1.3)
            // A very tall canvas gets wider, so that nothing is cut off.
            let factor = max((extent.height + 2 * PageLayout.canvasMargin) / height, 1)
            rect = CGRect(x: extent.midX, y: extent.midY, width: 0, height: 0)
                .insetBy(dx: -width * factor / 2, dy: -height * factor / 2)
            isCanvas = true
        }
    }

    struct Place: Equatable {
        let frame: CGRect
        /// How large one point of the page is.
        let scale: CGFloat
        /// What is shown in the frame, in the coordinates of the page.
        let region: CGRect

        /// The position of a point of the page among all pages.
        func contentPoint(_ point: CGPoint) -> CGPoint {
            CGPoint(x: frame.minX + (point.x - region.minX) * scale, y: frame.minY + (point.y - region.minY) * scale)
        }

        /// The same place with coordinates that begin at a point of the page.
        func beginning(at origin: CGPoint) -> Place {
            Place(frame: CGRect(origin: contentPoint(origin), size: .zero), scale: scale, region: .zero)
        }
    }

    static let gap: CGFloat = 14
    /// Room for the toolbar above and for scrolling past the end below.
    static let margin: CGFloat = 14
    /// The size of a page that hasn't been loaded yet.
    static let usualSize = CGSize(width: 612, height: 792)
    fileprivate static let canvasMargin: CGFloat = 36
    /// How far a canvas goes when it is open. PencilKit and layers aren't precise much farther away, so it is only larger if
    /// other software has put something there.
    static func canvasRoom(around extent: CGRect?) -> CGRect {
        let usual = CGRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)
        return extent.map { usual.union($0.insetBy(dx: -20_000, dy: -20_000)).integral } ?? usual
    }

    let size: CGSize
    private(set) var places: [Place] = []

    init(_ regions: [Region]) {
        let width = Self.mostCommonWidth(of: regions)
        var y = Self.margin
        for region in regions {
            let rect = region.rect
            let scale = region.isCanvas ? width / rect.width : min(width / rect.width, 1)
            let scaled = CGSize(width: rect.width * scale, height: rect.height * scale)
            let frame = CGRect(origin: CGPoint(x: (width - scaled.width) / 2, y: y), size: scaled)
            places.append(Place(frame: frame, scale: scale, region: rect))
            y += scaled.height + Self.gap
        }
        size = CGSize(width: width, height: y - Self.gap + Self.margin)
    }

    /// A canvas that is open, without other pages.
    init(canvas room: CGRect) {
        size = room.size
        places = [Place(frame: CGRect(origin: .zero, size: room.size), scale: 1, region: room)]
    }

    private static func mostCommonWidth(of regions: [Region]) -> CGFloat {
        let widths = regions.filter { !$0.isCanvas }.map(\.rect.width)
        let counts = widths.reduce(into: [:]) { $0[$1, default: 0] += 1 }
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
