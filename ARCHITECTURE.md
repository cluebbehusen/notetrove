# Architecture

This describes how the app works today. The files themselves are described in [Format/SPECIFICATION.md](Format/SPECIFICATION.md).

## Modules

| Module | Contents | Runs on |
|---|---|---|
| `NotebookFormat` | Pages, page lists, reading and writing files, clocks, and merging | iPad, Mac, Linux |
| `NotebookGeometry` | Outlines of shapes and connectors, recognizing drawn shapes, what a pen touches or a lasso encloses, and lining things up | iPad, Mac, Linux |
| `NotebookStore` | Libraries, private copies, saving, and the exchange with a shared folder | iPad, Mac |
| `NotebookRender` | Conversion to and from PencilKit, and pages as images | iPad, Mac |
| `NotebookEditing` | An open notebook: changes, undo, and when to save | iPad, Mac |
| `NotebookUI` | Everything that can be seen | iPad |

The first five are in `Packages/Notetrove` and are tested on a Mac without a simulator. `NotebookUI` is in `Packages/NotetroveUI`. The app in `App` only shows its root view.

`Format/reference` contains a second implementation of the format and of the merge rules in Python. Both implementations have to give the same results for the cases in `Format/merge-cases.jsonl`.

## From the pen to the file

1. A single `PKCanvasView` lies over all visible pages and contains only strokes that aren't part of a page yet (`CanvasController`).
2. PencilKit reports a stroke a moment after the pen was lifted. It is converted and added to the page as a `NotebookChange` (`NotebookSession.perform`). Every change returns the change that takes it back, and these are the undo steps.
3. The page draws the part that has changed as an image, and in the same frame the stroke leaves the canvas (`PageView`).
4. One second after the last change, the changed pages are saved into the private copy.
5. The private copy is then exchanged with the library: when a notebook is opened or closed, when someone leaves the app, when the library reports a change, and every twelve seconds while something is waiting.

## Shapes

A shape is an item on the page like an ink layer, and changes in the same way (`ItemChange`). New shapes go directly below the first ink layer, so writing is always on top of them.

When the pen rests at the end of a stroke, `SketchController` asks `ShapeSketch` what was drawn. If it is a shape, PencilKit has to give up the stroke, and a preview follows the pen until it is lifted. Then the stroke and the shape are added in two steps, so undo leads back to the stroke. PencilKit doesn't hand out unfinished strokes. This one is made from the positions of the pen and has the same width everywhere.

`SelectionController` knows what is selected. The pen reaches it through the lasso, and a finger through `PageGestures`. What lies completely inside of a selected shape moves with it. This is decided when the shape is selected, and nothing about it is stored.

A line or an arrow becomes a connector. Its ends attach to shapes that they are near (`AttachmentPoint`), and its finished line is stored, so that other software doesn't have to find a way. Every change of shapes goes through `LoadedPage.changes`, which also draws the attached connectors anew (`Diagram`, `ConnectorRoute`). While something is dragged, `ItemPreview` shows the connectors that follow. A connector outlives its shapes with a free end, and a line that still fits isn't touched, because other software may have drawn it in its own way.

A group is one item with others in it. Strokes that lie inside of a shape stay in their ink layer when it is grouped, because they belong to the shape anyway and can be erased there. Only strokes outside of all shapes go into an ink layer in the group. Connectors follow across the borders of groups.

While something moves, `Guides` finds places at which it lines up with other shapes or has equal gaps, and `GuideLines` shows them. The outlines are compared, however thick their lines are. `Arranging` contains everything else that changes the places, the order, and the locks of items.

Shapes and connectors can have a text. Its lines are stored with their places, because other software has other fonts. `labeled` breaks a text into lines, and makes a shape taller if there isn't enough room in it (`TextLayout`). On a connector, the text is beside the line (`TextPlace`). While someone types, `LabelEditor` shows a text view where the text will be, and the page gets the text in one step at the end. Paragraphs that someone doesn't change keep what other software has given them, such as lists and bold words.

A selection can move to another page. Both pages change in one step or not at all, and the page that gets the strokes and shapes is written first. If the app is stopped in between, they are on both pages.

## Canvases

A canvas is a page without a size, and its items can be anywhere. Between the other pages, it is a picture of everything on it (`CanvasPreviewView`), as wide as they are. A tap opens it on top of the pages in a second `PagesController`, which has only this page and no edges. Nothing is drawn below it in the meantime.

An open canvas is too large for one picture, so `CanvasPageView` draws it in tiles of 512 pixels, and only near what can be seen (`TileGrid`). The tiles of the last zoom stay until the new ones are there. The dots are only shown and aren't in the file. `CanvasBoard` decides how far someone can zoom and move: one screen beyond everything on the canvas.

PencilKit only takes strokes at positive coordinates and isn't precise at large ones. The `PKCanvasView` therefore gets coordinates that begin a little before what can be seen, on canvases and on pages.

## Where the libraries are

There are two places for libraries: iCloud Drive, and the app's folder on this iPad (`LibraryFolder`). Every folder that is directly in one of them is a library, also if someone has made it in the Files app. A folder from anywhere else can be opened, too, and is a single library.

A `LibraryModel` stands for a place, and everything it shows is filtered by the library that someone has chosen. The private copies belong to the place, so notebooks can move between its libraries like between folders. `AppModel` keeps one model for each place, because two would work on the same private copies.

Until someone chooses, the app shows iCloud Drive if the iPad is signed in and has no notebooks yet. When iCloud Drive is turned off, the app shows the notebooks on the iPad, says why, and returns to iCloud Drive when it is back.

`Library.move` moves one notebook to another place:

1. An exchange brings everything into the private copy.
2. The whole package is copied, including files that the app doesn't know. It gets its name when it is complete.
3. An exchange between the private copy and the new place shows that everything has arrived.
4. The private copy is handed over with its history.
5. The original goes to the trash.

If a step fails, the original stays, and moving it again continues with the copy that is already there.

A folder doesn't always contain or report files that iCloud hasn't downloaded yet, so a metadata query looks for them and asks for their download (`CloudQuery`). The rest of the app treats iCloud Drive like any other folder.

The simulator has no iCloud Drive. In debug builds, the launch argument `-usesLocalFolderAsCloud YES` puts an ordinary folder in its place.

## Private copies

The app never edits the files in the library directly. A sync service can replace them at any time, bring back an old version without a word, or deliver only some of them. Each device therefore has a private copy of every notebook that it has opened.

An exchange reads what has changed on both sides, merges it, saves the result into the private copy, and then writes what the library lacks. A file is only replaced if it is still the one that was read. Otherwise the exchange starts again. Merging doesn't depend on the order of the two sides, so devices that merge the same versions independently get the same result.

These rules protect what people have written:

- A file that can't be read is never replaced, and the app says so in its place.
- When two versions can't be combined, both are kept, one after the other.
- The version of a page from before a merge stays in the page history for 30 days.
- Nothing is written into a folder whose `notebook.json` is missing or unreadable, because it could belong to another notebook.
- A private copy is removed when someone deletes its notebook in the app, or after 30 days without use. In both cases, only if an exchange has sent everything and found nothing damaged in the library. Otherwise the private copy of a deleted notebook stays for 30 days.
- If the notebook is gone because someone has deleted it elsewhere, its private copy goes after 30 days, too, unless it has edits that were never sent.

`UnreliableCloudTests` runs three devices against a simulated sync service that delays, reverts, and loses files.

## Threads

The user interface and `NotebookSession` are on the main actor. Each `PrivateCopy` and the `Library` are actors, so saving never blocks the pen. Everything that draws with PencilKit runs on the global actor `InkRendering`, because PencilKit can deadlock when several threads draw at once.
