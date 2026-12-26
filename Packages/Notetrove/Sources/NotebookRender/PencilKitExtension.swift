import CoreGraphics
import Foundation
import NotebookFormat
import PencilKit

/// The sizes that PencilKit has given the points of a stroke, more precise than the visible width. See section 12 of the
/// specification.
struct RawSizes {
    private static let scale = 100_000.0

    private let widths: [Double]
    private let heights: [Double]

    init?(_ stroke: Stroke) {
        guard let fields = stroke.pencilKitExtension, let count = stroke.fields["n"]?.integer,
            let widths = Self.values(fields["sizeW"], count: count)
        else { return nil }
        self.widths = widths
        heights = Self.values(fields["sizeH"], count: count) ?? widths
    }

    func size(at index: Int) -> CGSize {
        CGSize(width: widths[index], height: heights[index])
    }

    static func fields(for sizes: [CGSize], isNeeded: Bool) -> JSONObject {
        guard isNeeded, let widths = channel(sizes.map(\.width)), let heights = channel(sizes.map(\.height)) else {
            return [:]
        }
        return widths == heights ? ["sizeW": widths] : ["sizeW": widths, "sizeH": heights]
    }

    private static func values(_ json: JSONValue?, count: Int) -> [Double]? {
        if let constant = json?.integer {
            return Array(repeating: Double(constant) / scale, count: count)
        }
        guard case .integers(let differences)? = json, differences.count == count else { return nil }
        var total = 0
        return differences.map { difference in
            total = total.addingReportingOverflow(difference).partialValue
            return Double(total) / scale
        }
    }

    private static func channel(_ values: [CGFloat]) -> JSONValue? {
        let steps = values.compactMap { Int(exactly: (Double($0) * scale).rounded()) }
        guard steps.count == values.count, let first = steps.first else { return nil }
        guard steps.contains(where: { $0 != first }) else { return JSONValue(first) }
        return .integers([first] + zip(steps.dropFirst(), steps).map { $0 - $1 })
    }
}

/// Keeps the grain of a cut stroke in place. PencilKit doesn't say what is in it.
enum RenderStateCoding {
    static func encode(_ state: PKStroke.RenderState?) -> JSONValue? {
        do {
            return try state.map { .string(try JSONEncoder().encode($0).base64EncodedString()) }
        } catch {
            return nil
        }
    }

    static func decode(_ json: JSONValue?) -> PKStroke.RenderState? {
        guard let data = json?.string.flatMap({ Data(base64Encoded: $0) }) else { return nil }
        do {
            return try JSONDecoder().decode(PKStroke.RenderState.self, from: data)
        } catch {
            // A newer version of PencilKit may have written it. The grain then starts somewhere else.
            return nil
        }
    }
}
