import CoreGraphics
import Foundation
public import NotebookFormat
public import PencilKit

/// How the size of a PencilKit point relates to the visible width of the mark. See appendix A of the specification.
struct Nib {
    let factor: Double
    let offset: Double
    let flatness: Double

    init(_ ink: Ink) {
        (factor, offset, flatness) =
            switch ink {
            case .pen, .monoline: (2, -4, 1)
            case .fountain: (2, -4, 0.25)
            case .marker: (1.448, 0, 0.238)
            case .reed: (2, 0, 0.1)
            case .pencil, .crayon: (1.7, 0, 1)
            case .watercolor: (1.65, 0, 1)
            }
    }

    static let smallestWidth = 0.25
    private static let roundingError = 0.011

    func width(for size: Double) -> Double {
        max(size * factor + offset, Self.smallestWidth)
    }

    func size(for width: Double) -> Double {
        (width - offset) / factor
    }

    /// PencilKit flattens some nibs itself, so its sizes are the same in both directions unless the nib was changed.
    func size(for point: StrokePoint) -> CGSize {
        let width = size(for: point.width)
        let isUsual = abs(point.height - point.width * flatness) < Self.roundingError
        return CGSize(width: width, height: isUsual ? width : size(for: point.height / flatness))
    }
}

extension Ink {
    init?(_ type: PKInk.InkType) {
        switch type {
        case .pen: self = .pen
        case .monoline: self = .monoline
        case .fountainPen: self = .fountain
        case .reed: self = .reed
        case .marker: self = .marker
        case .pencil: self = .pencil
        case .crayon: self = .crayon
        case .watercolor: self = .watercolor
        @unknown default: return nil
        }
    }

    public var pencilKitType: PKInk.InkType {
        switch self {
        case .pen: .pen
        case .monoline: .monoline
        case .fountain: .fountainPen
        case .reed: .reed
        case .marker: .marker
        case .pencil: .pencil
        case .crayon: .crayon
        case .watercolor: .watercolor
        }
    }

    /// PencilKit places the grain of these by the exact size of each point.
    var isGrainy: Bool {
        switch self {
        case .reed, .pencil, .crayon, .watercolor: true
        case .pen, .monoline, .fountain, .marker: false
        }
    }
}

extension StrokeID {
    /// The id that PencilKit gives a stroke when it is read from a file.
    public var uuid: UUID {
        let bytes = withUnsafeBytes(of: value.bigEndian, Array.init)
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 0))
    }

    public init(_ uuid: UUID) {
        let bytes = uuid.uuid
        self.init(value: [bytes.0, bytes.1, bytes.2, bytes.3].reduce(0) { $0 << 8 | UInt32($1) })
    }
}

// MARK: - To PencilKit

extension PKStroke {
    public init(_ stroke: Stroke) {
        let nib = Nib(stroke.ink)
        let raw = RawSizes(stroke)
        let points = stroke.points.enumerated().map { index, point in
            let size = raw?.size(at: index) ?? nib.size(for: point)
            return PKStrokePoint(
                location: CGPoint(x: point.x, y: point.y),
                timeOffset: point.time,
                size: size,
                opacity: point.opacity,
                force: point.force,
                azimuth: point.angle,
                altitude: point.altitude,
                secondaryScale: point.spread,
                threshold: point.threshold,
                lateralJitter: point.jitter
            )
        }
        let start = Date(timeIntervalSince1970: Double(stroke.start ?? 0) / 1000)
        self.init(
            ink: PKInk(stroke.ink.pencilKitType, color: stroke.color.platformColor),
            path: PKStrokePath(controlPoints: points, creationDate: start),
            transform: CGAffineTransform(stroke.transform),
            mask: stroke.mask.map(PlatformPath.init),
            randomSeed: UInt32(truncatingIfNeeded: stroke.seed ?? 0),
            id: stroke.id.uuid
        )
        renderGroupID = stroke.wetGroup
        renderState = RenderStateCoding.decode(stroke.pencilKitExtension?["renderState"])
    }
}

extension CGAffineTransform {
    init(_ transform: PageTransform) {
        self.init(a: transform.a, b: transform.b, c: transform.c, d: transform.d, tx: transform.e, ty: transform.f)
    }
}

extension PlatformPath {
    fileprivate convenience init(_ mask: StrokeMask) {
        #if canImport(UIKit)
            self.init(cgPath: CGPath.make(mask.path))
            usesEvenOddFillRule = mask.usesEvenOddRule
        #else
            self.init(cgPath: CGPath.make(mask.path))
            windingRule = mask.usesEvenOddRule ? .evenOdd : .nonZero
        #endif
    }

    fileprivate var strokeMask: StrokeMask {
        #if canImport(UIKit)
            StrokeMask(path: PathData(cgPath), usesEvenOddRule: usesEvenOddFillRule)
        #else
            StrokeMask(path: PathData(cgPath), usesEvenOddRule: windingRule == .evenOdd)
        #endif
    }
}

// MARK: - From PencilKit

extension Stroke {
    /// Converts a stroke that PencilKit has made, without what never changes how it looks.
    ///
    /// `nil` if the ink isn't part of the format, or if a point is out of range. `offset` is added to every position, for
    /// a stroke that was drawn in the coordinates of another page.
    public init?(_ stroke: PKStroke, id: StrokeID? = nil, offset: CGPoint = .zero) {
        guard let ink = Ink(stroke.ink.inkType) else { return nil }
        let nib = Nib(ink)
        let controls = Array(stroke.path)
        let points = StrokeReduction.reduce(controls.map { StrokePoint($0, nib: nib, offset: offset) }, ink: ink)
        guard
            var result = Stroke(
                id: id ?? StrokeID(stroke.id),
                ink: ink,
                color: PageColor(stroke.ink.color),
                points: points
            )
        else { return nil }

        let start = stroke.path.creationDate.timeIntervalSince1970
        result.start = start > 0 ? Int(start) * 1000 : nil
        result.duration = controls.last.flatMap { Int(exactly: ($0.timeOffset * 1000).rounded()) }.flatMap {
            $0 > 0 ? $0 : nil
        }
        result.transform = PageTransform(stroke.transform)
        result.mask = stroke.mask?.strokeMask
        result.wetGroup = stroke.renderGroupID
        if ink.isGrainy {
            result.seed = Int(stroke.randomSeed)
        }
        result.setPencilKitExtension(
            RawSizes.fields(for: controls.map(\.size), isNeeded: ink.isGrainy || !nib.keeps(controls.map(\.size))),
            renderState: RenderStateCoding.encode(stroke.renderState)
        )
        self = result
    }
}

extension Nib {
    /// Whether these sizes can be computed from the visible width again.
    fileprivate func keeps(_ sizes: [CGSize]) -> Bool {
        sizes.allSatisfy { size in
            size.width == size.height && size.width * factor + offset >= Self.smallestWidth
        }
    }
}

extension StrokePoint {
    fileprivate init(_ point: PKStrokePoint, nib: Nib, offset: CGPoint) {
        let width = nib.width(for: point.size.width)
        self.init(
            x: point.location.x + offset.x,
            y: point.location.y + offset.y,
            width: width,
            height: width * nib.flatness,
            angle: point.azimuth,
            force: point.force,
            altitude: point.altitude,
            opacity: point.opacity,
            spread: point.secondaryScale,
            threshold: point.threshold,
            jitter: point.lateralJitter
        )
    }
}

extension PageTransform {
    init(_ transform: CGAffineTransform) {
        self.init(a: transform.a, b: transform.b, c: transform.c, d: transform.d, e: transform.tx, f: transform.ty)
    }
}
