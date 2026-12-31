import CoreGraphics
import NotebookFormat
import Observation

/// What the controls around the pages need to know about them, and the other way around.
@Observable
final class EditorState {
    /// Counted from one.
    var currentPage = 1
    var isScrolling = false
    /// Where the selected strokes are on the screen, `nil` if nothing is selected.
    var selection: CGRect?
    /// The connector that is selected alone.
    var selectedConnector: PageConnector?
    /// Whether a stroke couldn't be added to a page. It has disappeared, and someone has to know.
    var hasLostStroke = false

    /// Where the Pencil palette is open.
    var palette: PalettePlace?
    /// The tool whose settings are open in the rail.
    var openSettings: Tool?

    /// Opens the palette, or closes it.
    @ObservationIgnored var togglePalette: (() -> Void)?
    @ObservationIgnored var showPage: ((PageID) -> Void)?
    @ObservationIgnored var selectionActions: ((SelectionAction) -> Void)?
}
