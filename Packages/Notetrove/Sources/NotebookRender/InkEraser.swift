import CoreGraphics
import Foundation
public import NotebookFormat
import PencilKit

/// Cuts strokes where a round eraser has passed over them.
public enum InkEraser {
    /// What is left of a stroke, as new strokes with ids from `newID`.
    ///
    /// `nil` if the eraser hasn't changed anything, or if a part couldn't be stored. The stroke then has to stay.
    public static func remains(
        of stroke: Stroke,
        erasedAlong path: [PagePoint],
        radius: Double,
        newID: () -> StrokeID
    ) -> [Stroke]? {
        let width = Nib(.pen).size(for: 2 * radius)
        let size = CGSize(width: width, height: width)
        let points = path.map {
            PKStrokePoint(
                location: CGPoint($0),
                timeOffset: 0,
                size: size,
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: StrokePoint.upright
            )
        }
        let original = PKStroke(stroke)
        let eraser = PKStrokePath(controlPoints: points, creationDate: .distantPast)
        let rest = PKDrawing(strokes: [original]).erasingPath(eraser).strokes
        if rest.count == 1, rest[0].mask?.cgPath == original.mask?.cgPath, rest[0].path.count == original.path.count {
            return nil
        }
        let parts = rest.compactMap { Self.stroke($0, cutFrom: stroke, original, id: newID()) }
        return parts.count == rest.count ? parts : nil
    }

    /// Keeps the stored points if PencilKit has only changed what is visible of them.
    private static func stroke(_ rest: PKStroke, cutFrom stroke: Stroke, _ original: PKStroke, id: StrokeID) -> Stroke?
    {
        guard let converted = Stroke(rest, id: id) else { return nil }
        guard rest.path.count == original.path.count, rest.transform == original.transform,
            zip(rest.path, original.path).allSatisfy({ $0.location == $1.location })
        else { return converted }
        var copy = stroke.copy(as: id)
        copy.mask = converted.mask
        copy.setPencilKitExtension(
            (stroke.pencilKitExtension ?? [:]).removing(["renderState"]),
            renderState: converted.pencilKitExtension?["renderState"]
        )
        return copy
    }
}
