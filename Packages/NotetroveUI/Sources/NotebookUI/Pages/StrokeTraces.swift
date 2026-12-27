import NotebookFormat
import NotebookGeometry

/// The outlines of the strokes on the page that a tool is on. It passes most of them many times.
final class StrokeTraces {
    private var page: PageID?
    private var known: [StrokeID: (stroke: Stroke, trace: StrokeTrace)] = [:]

    func trace(of stroke: Stroke, on page: PageID) -> StrokeTrace {
        if page != self.page {
            forget()
            self.page = page
        }
        if let known = known[stroke.id], known.stroke == stroke { return known.trace }
        let trace = StrokeTrace(stroke)
        known[stroke.id] = (stroke, trace)
        return trace
    }

    func forget() {
        page = nil
        known = [:]
    }
}
