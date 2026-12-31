public import NotebookFormat

extension Stroke {
    /// A stroke along these points that has the same width everywhere. For one that PencilKit didn't finish.
    public init?(along points: [PagePoint], ink: Ink, color: PageColor, width: Double, id: StrokeID) {
        let nib = Nib(ink)
        let points = points.map { point in
            StrokePoint(x: point.x, y: point.y, width: width, height: width * nib.flatness)
        }
        self.init(id: id, ink: ink, color: color, points: StrokeReduction.reduce(points, ink: ink))
    }
}
