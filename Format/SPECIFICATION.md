# Notetrove notebook format

Version 0.1. This is a draft, and it can change in incompatible ways until version 1.0.

A notebook is a folder with JSON files and the original PDFs and images. Page files are compressed with gzip. This document describes everything a program needs to read and write notebooks. No Apple framework is required.

The words MUST, SHOULD, and MAY have the meanings defined in RFC 2119.

## 1. Overview

- Objects are stored with both their settings and their finished form. A connector, for example, names the two shapes it joins and also contains the path it took. Readers draw the finished form. Editors change the settings and compute the finished form again.
- Each page is a file of its own. Devices that edit different pages change different files. `notebook.json` changes only when the page list or a setting changes.
- Everything in `derived/` can be deleted and computed again.
- Software keeps fields, items, and files that it doesn't know.
- Software reports a page that is damaged or missing. It never shows such a page as blank, and never overwrites it.

## 2. Package layout

```
Distributed Systems.notetrove/
  notebook.json              page order and notebook settings, plain JSON
  pages/<page id>.json.gz    one file per page: background, ink, text, objects
  assets/<sha256>.<ext>      original PDFs and images, never modified
  derived/                   previews and recognized text, can be deleted
```

- The folder name without its extension is the notebook's title. Renaming the folder renames the notebook.
- Identifiers are lowercase UUIDs. `<page id>` in a file name MUST equal the page's `id`. A file named after one page that contains another is unreadable.
- Page files are gzipped JSON, as a single gzip member with nothing after it. A notebook with `"pageFiles": "plain"` uses `pages/<page id>.json` without compression, for people who keep notebooks in version control. Readers MUST accept both in any notebook, and SHOULD try the form that `pageFiles` names first. If both exist for a page, they are two versions of it (section 10).
- Ignore names that start with a dot. A file in `pages/` with any other name, such as `<page id> (conflicted copy).json.gz`, was probably made by a sync service. If its `id` belongs to a page of the notebook, it is another version of that page.
- An asset's name is the lowercase SHA-256 of its contents, a dot, and an extension of 1 to 8 characters from `a`-`z` and `0`-`9`. Assets are therefore immutable, and the same PDF or image is stored once however many pages use it. Software MUST NOT delete unused assets on its own: another device may have started using one. It MAY offer to, when every page is present and readable.
- Software MUST ignore and preserve files it does not recognize, such as `.DS_Store`.
- For sending by mail or over the web, the folder MAY be zipped, with the notebook folder as the single top-level entry, as `.notetrovez`. Software unpacks it before editing.

## 3. JSON rules

- UTF-8, no byte order mark. Object keys are unique. Numbers are IEEE 754 doubles: they are read as the nearest double, which some JSON libraries do not do for long decimals. `NaN`, `Infinity`, and numbers beyond the range of a double are invalid.
- Readers MUST NOT depend on key order or whitespace.
- Writers SHOULD use the canonical layout, so that line-based tools give useful differences: `{` on its own line; each top-level key on its own line, indented by one space; each entry of `pages`, `bookmarks`, `items`, and `strokes` on its own line, indented by one more space per level; no other whitespace outside strings; a final newline. Keys keep the order in which they were read; new keys go in the order used in this document. Gzip files have no name and a zero time stamp.
- Writers SHOULD round lengths and angles they compute to 3 decimals, and `at`, `points`, `crop`, and `transform` to 6. Numbers read from a file MUST read as the same double after they are written back, and are written without an exponent.
- Colors are `#RRGGBBAA`, uppercase, sRGB, not premultiplied. They are the colors for a light page (section 9).
- Texts are the same only if they have the same code points. An accented letter can be one code point or two, and software MUST NOT treat the two forms as equal when it compares keys or contents.
- Unless stated otherwise a missing optional field has the default given here. Software MUST preserve unknown fields when it rewrites a file.

## 4. `notebook.json`

| Field | Type | Meaning |
|---|---|---|
| `format` | string | Always `"notetrove"` |
| `version` | string | `"major.minor"`, see section 11 |
| `id` | UUID | Identity of the notebook. A folder copied in a file manager has the same `id`. Before editing a notebook whose `id` it already knows from another place, software MUST give it a new one |
| `created` | string | ISO 8601 UTC |
| `writer` | object | `name` and `version` of the last software to write the file |
| `clock` | object | Version vector, section 10 |
| `merged` | integer | Version of the merge rules that last settled a conflict in this file, section 10 |
| `pageFiles` | string | `gzip` (default) or `plain` |
| `defaults` | object | `size` and `pattern` for new pages |
| `pages` | array | Page ids in reading order. This list is authoritative |
| `deletedPages` | object | Page id → `{"clock": …, "at": "2026-12-26T12:00:00Z"}`: deletion marks, section 10. `at` is in UTC and whole seconds. A page may be listed in `pages` and have a mark; readers show every listed page |
| `bookmarks` | array | `{"page": id, "title": string}` |
| `tags` | array | Strings, for the notebook as a whole |
| `cover` | string | Name of the cover, for example `kyoto-sakura`. Without it, a library shows the first page |
| `paper` | string | `auto` (default): readers with a dark appearance MAY show dark pages. `light`: always show pages light (section 9) |

`format`, `version`, `id`, `clock`, and `pages` are required.

Covers are pictures that come with the software and are not in the notebook. The folder `Covers` next to this one has those of the app. Their names never change, but a picture may be drawn again. Other software SHOULD begin the names of its own covers with a reverse-DNS name, for example `com.example.waves`. Software that does not know a cover MUST keep the name when it writes the file, and SHOULD show the first page. A cover is a text that is not empty. Readers treat any other value like a cover they do not know.

If a listed page has no file, the page is **missing**: it may not have been downloaded yet. Software MUST say so and MUST NOT drop it from the list. If a readable page file is not listed and no deletion mark covers it, software SHOULD list it again, after the page in its `conflictOf` or otherwise at the end, and tell the person. If `notebook.json` is lost, the pages alone are enough to rebuild the notebook apart from their order. Software MUST ask before it writes the rebuilt file.

## 5. Pages

```json
{
 "format":"notetrove-page",
 "version":"0.1",
 "id":"5a7c…",
 "clock":{"9b1f04c2":3},
 "size":[612,792],
 "background":{"color":"#FFFFFFFF","pattern":{"type":"ruled","spacing":24,"origin":[0,96]}},
 "items":[ … ]
}
```

`format`, `version`, `id`, `clock`, and `items` are required, and `size` is required unless the page is a canvas. Both sizes are greater than 0 and at most 20,000.

A page with `"canvas": true` is a canvas. It has no edges: items can be anywhere, also at negative coordinates, and nothing is clipped. Its `background` MAY have a `color`. A `size` is ignored, and so are the `asset` and the `pattern` of the background. Software that shows or prints all of a canvas uses the box around its items. An editor MAY show lines or dots on it, which are not part of the file.

**Coordinates.** The unit is the PDF point, 1/72 inch. The origin is the top left corner, x grows to the right and y grows downward. All geometry in a page file is in page coordinates, including inside groups. Positive angles turn clockwise on screen. Content outside the page is clipped when drawn and kept when saved.

**`background`** (optional) is drawn first, in this order:

1. `color`, default white.
2. `asset`: `{"file": asset name, "page": 1-based PDF page, default 1, "rect": [x, y, width, height], default the whole page}`. For a PDF, the *visible* page is its crop box turned clockwise by its `/Rotate` value; that visible page is stretched to fill `rect`. PNG and JPEG files are stretched to fill `rect` the same way, after applying their EXIF orientation. Other image types are not allowed as assets of a page.
3. `pattern`:

| Field | Default | Meaning |
|---|---|---|
| `type` | `"blank"` | `blank`, `ruled` (horizontal lines), `grid`, or `dots` |
| `spacing` | 24 | Distance between lines or dots, at least 1 |
| `origin` | `[0, 0]` | Lines are at `origin.y + k·spacing` and `origin.x + k·spacing`, for k = 0, 1, 2 … up to the page edge. There is no line with a negative k, but each line spans the whole width or height of the page |
| `color` | `#C9D3E0FF` | |
| `width` | 0.5 (dots: 1.4) | Line width or dot diameter. Readers MAY leave out a pattern of more than 100,000 lines or dots |
| `margin` | none | x of a vertical margin line, 0.7 wide, with any `type` |
| `marginColor` | `#E8A5A5FF` | |

**`items`** is drawn after the background, first item at the bottom. Every item has `type` and `id`, and MAY have `locked` (default `false`; editors do not move or change it). Item ids are unique within a page, and so are stroke ids.

A page copied by the merge rules of section 10 has `conflictOf`, the id of the page it conflicts with.

**`merged`** (optional) is the version of the merge rules that last settled a conflict in this page, section 10.

**`erased`** (optional) lists the ids of strokes that were on the page and were erased, in ascending order. Without it, a stroke that only one of two versions has could have been written on one device or erased on the other. Software that erases a stroke MUST add its id, unless no other device can have seen the stroke, and MUST remove the id if the stroke comes back. If the list grows beyond 2,000 entries, it MAY be shortened. An erased stroke that is not listed can return after a merge.

A new page SHOULD have its empty ink layers from the start. Two devices that each add a layer of their own have changed more than strokes, and their writing cannot be combined.

## 6. Ink

```json
{"type":"ink","id":"…","role":"notes","strokes":[
  {"id":"309d6b79","ink":"pen","color":"#1C2230FF","start":1790000000000,"duration":25,"n":4,
   "x":[7612,120,134,98],"y":[7100,-30,-12,8],"w":[1450,210,120,40],"angle":820,"force":[600,150,100,50]}]}
```

An ink item is a layer of strokes, first at the bottom. `role` is `notes` (default) or `highlight`; it tells editors where new strokes go and does not affect drawing. `blend` is `normal` (default) or `multiply`, applied to the layer as a whole against what lies beneath it.

### 6.1 Stroke fields

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | 8 hexadecimal digits, lowercase, unique among the strokes of the page. Stable while the stroke is moved or recolored. A stroke that comes from another page gets a new one if its own is taken |
| `ink` | yes | See 6.4 |
| `color` | yes | |
| `n` | yes | Number of control points, 1 to 100,000 |
| channels | `x` `y` `w` | See below |
| `start` | no | When the stroke began, milliseconds since 1970 UTC |
| `duration` | no | How long it took, in milliseconds. Used when `t` is absent; the points are then evenly spaced in time |
| `transform` | no | `[a, b, c, d, e, f]`: x′ = a·x + c·y + e, y′ = b·x + d·y + f. Applied to the finished mark, including its width and mask |
| `mask` | no | `{"d": path, "rule": "nonzero" or "evenodd"}`. Only the part of the mark inside the path is visible. Coordinates are before `transform`. This is how partial erasing is stored |
| `seed` | no | Random seed for `reed`, `pencil`, `crayon`, and `watercolor`. Other inks do not need one |
| `wet` | no | UUID. Neighboring strokes with the same value were drawn while still wet and blend as one mark instead of darkening where they overlap. They MUST share `ink`, `color`, and opacity |
| `ext` | no | Section 12 |

A **channel** holds one quantity for every control point as scaled integers. It is either one integer, meaning the same value at every point, or an array of exactly `n` integers: the first value, then the difference from each value to the next. To decode, take the running sum and divide by the scale.

| Channel | Scale | Default | Meaning |
|---|---|---|---|
| `x`, `y` | 100 | required | Position in points |
| `w` | 1000 | required | Nib length: the full visible width of the mark along the nib's long axis, in points |
| `h` | 1000 | same as `w` for every ink | Nib thickness: full visible width across the long axis |
| `angle` | 1000 | 0 | Direction of the nib's long axis, radians clockwise from +x. For a pen with barrel roll this includes the roll. Values MUST be continuous: they may pass π rather than jump by 2π |
| `t` | 1000 | see `duration` | Seconds since `start` |
| `force` | 1000 | 1000 | Pressure, 1 = average. Already reflected in `w`: do not apply it again |
| `altitude` | 1000 | 1571 | Pen tilt in radians: π/2 is upright, 0 is flat. Informational |
| `opacity` | 1000 | 1000 | Multiplies the ink's opacity |
| `spread`, `threshold`, `jitter` | 1000 | 1000, 0, 0 | Texture controls. Readers MAY ignore them |

### 6.2 Curve

The points are control points of a uniform cubic B-spline. The curve doesn't pass through them. For n = 1 the mark is a single dab. Otherwise add a phantom point at each end by reflection, P₋₁ = 2P₀ − P₁ and Pₙ = 2Pₙ₋₁ − Pₙ₋₂, so that the curve starts at P₀ and ends at Pₙ₋₁. For segment i from 0 to n − 2 and 0 ≤ t ≤ 1:

```
C(t) = [ (1−t)³·Pᵢ₋₁ + (3t³−6t²+4)·Pᵢ + (−3t³+3t²+3t+1)·Pᵢ₊₁ + t³·Pᵢ₊₂ ] / 6
```

Every channel is interpolated with the same weights, `w`, `h`, and `angle` included. As a Bézier curve, segment i has end points C(0) and C(1) and control points (2Pᵢ + Pᵢ₊₁)/3 and (Pᵢ + 2Pᵢ₊₁)/3.

### 6.3 Mark

The mark is the area swept by an ellipse with full axes `w` and `h`, turned by `angle` and centered on the curve. It is filled once, so a stroke that crosses itself does not darken. Readers MAY approximate it: draw an ellipse at least every 1.5 points of travel, or every half nib thickness if that is less, and between neighboring ellipses the quadrilateral that joins the two outermost points of each, measured at right angles to the direction of travel. Put everything into one path with the non-zero rule and make all parts wind the same way. For a direction with unit normal (u, v) in the nib's own axes and half axes a, b, the outermost point is (a²u, b²v) / √(a²u² + b²v²).

### 6.4 Inks

| `ink` | Usual nib (informative) | Opacity for readers without texture support |
|---|---|---|
| `pen`, `monoline` | round | 1 |
| `fountain` | `h` = ¼ `w` | 1 |
| `reed` | `h` = ⅒ `w` | 1 |
| `marker` | `h` ≈ 0.24 `w` | 0.92 |
| `pencil` | round, grainy | 0.8 |
| `crayon` | round, coarse | 0.6 |
| `watercolor` | round, soft edges | 0.5 |

Final opacity = ink opacity × color alpha × mean of the `opacity` channel, at most 1. Draw an unknown ink as `pen`.

### 6.5 Keeping ink small

Handwriting takes up most of a notebook. Unless the person asked to keep full pen data, writers SHOULD reduce what never changes how a finished stroke looks:

- `force`: round to steps of 0.05. Don't leave it out, because it can't be computed from the width
- `t`: leave it out, and use `duration`
- differences in `altitude`, and in `angle` for `pen` and `monoline`: store one mean value. The other inks need the angle at every point
- `w` and `h`: round to 0.01 points, except for `marker`, `reed`, `pencil`, `crayon`, and `watercolor`
- `seed`: leave it out where it has no effect
- `start`: round down to whole seconds
- for a stroke cut by an eraser, control points that do not shape its visible part. Keep Pᵢ₋₁ to Pᵢ₊₂ for every segment i that touches the visible part, plus one more on each side. Do not trim `pencil`, whose grain would move, or a stroke whose `opacity` varies

With these reductions and compression, pen writing takes about 140 bytes per letter, or about 100 KB for a page of 150 words.

## 7. Text

```json
{"type":"text","id":"…","frame":[76,192,480,192],"flow":"ruled","size":15,"font":"sans","color":"#1C2230FF",
 "paragraphs":[{"style":"body","list":"bullet","runs":[{"text":"Offsets make "},{"text":"replay idempotent","italic":true}]}],
 "lines":[{"p":0,"from":0,"to":30,"x":96,"baseline":334,"width":188.4,"marker":"•"}]}
```

- `frame` is `[x, y, width, height]`; `rotation` in degrees turns the item about the frame's center.
- `flow` is `box` (default), a free text box, or `ruled`, text whose baselines follow the page's ruled lines.
- `frame` and `paragraphs` are required. `size` is the base size in points (default 15), `font` is `sans` (default), `serif`, `mono`, or `rounded`, `color` the default color (default `#000000FF`).
- A paragraph has `runs`, and optionally `style` (`body` by default, `heading`, `subheading`, `caption`, `code`), `align` (`start`, `center`, `end`), `indent` (0, 1, 2 …), `list` (`bullet`, `number`, `check`), and `checked`. Headings and subheadings are bold, `code` uses the `mono` font, and `caption` is 0.8 × the base size, unless a run or line says otherwise.
- A run has `text` without line breaks, and optionally `bold`, `italic`, `underline`, `strike`, `color`, `font`, and `link`. A link is a web or mail address (`http`, `https`, `mailto`), `#<page id>` for a page in this notebook, or `notetrove:<notebook id>#<page id>`. Readers MUST NOT follow other schemes.
- `continuesIn`, on the text item, is `{"page": id, "item": id}`: the last paragraph carries on in that text item. Each page owns its text, so pages can still be moved, deleted, and merged independently. If the target no longer exists, the text simply ends.

`lines` contains the finished layout, so that line breaks stay the same whatever fonts a reader has, and handwriting around the text stays in the right place. Each line gives the paragraph index `p`, the characters `from` ≤ i < `to` of that paragraph's joined run text counted in Unicode code points, and the `x` of its left edge, its `baseline`, and its `width`. `size` overrides the text item's size. `marker` is a list marker in the line's size, drawn right-aligned and ending 6 points left of `x`. A space at which a line was broken belongs to no line, and `width` does not include trailing spaces. Every other character is in exactly one line with a width above 0, and the lines of a paragraph are in order. Readers MUST use these positions when `lines` is present, and SHOULD scale each line horizontally to `width`.

`lines` is required for text in shapes and connectors. If a text item has none, lay it out in the frame, with the first baseline 1 × size below the top and a line height of 1.25 × size (for `ruled`, on the rules of the page from the first one inside the frame), 20 points per `indent` level and another 20 for lists, headings at 1.35 × and subheadings at 1.1 × the base size.

Editors MUST recompute `lines` when the text or frame changes, and on ruled paper place each baseline up to 2 points above a rule.

## 8. Objects

### 8.1 Shapes

```json
{"type":"shape","id":"…","kind":"rectangle","frame":[260,150,120,60],"rotation":0,"radius":10,
 "stroke":{"color":"#33415CFF","width":1.5,"dash":"solid"},"fill":{"color":"#EAF1FBFF"},"text":{…}}
```

`frame` and `kind` are required, and the width and height of the frame are not negative. `kind` is `rectangle` (with optional corner `radius`; readers draw at most half the shorter side), `ellipse`, `triangle` (top center, bottom right, bottom left), `diamond` (the midpoints of the frame's sides), `polygon`, or `polyline`. The last two have `points`, a list of `[u, v]` pairs from 0 to 1 relative to the frame. A polygon is closed; a polyline is open and never filled. Fill first, then stroke, centered on the outline. Both are optional; a stroke needs `color` and `width`, a fill needs `color`. `dash` is `solid` (default), `dashed` (4 and 3 line widths) or `dotted` (0.01 and 2.2 line widths), with round caps and joins. `text` has the fields of section 7 except `type`, `id`, `frame`, and `flow`; its `lines` are in page coordinates and turn with the shape. Mark the frame of an unknown `kind` with a dashed outline, and draw an unknown `dash` as a solid line.

### 8.2 Connectors

```json
{"type":"connector","id":"…","from":{"item":"…","at":[1,0.5]},"to":{"point":[452,180]},"route":"orthogonal",
 "stroke":{"color":"#33415CFF","width":1.5},"start":"none","end":"triangle","path":"M380 180 L452 180","text":{…}}
```

Lines and arrows are connectors too. `from`, `to`, `path`, and `stroke` are required. An end is either attached, `{"item": id, "at": [u, v]}` with a position from 0 to 1 relative to that item's frame, turned with it (only items that have a `frame` can be attached to, so not groups or ink); or free, `{"point": [x, y]}`. `route` is `straight`, `curve`, or `orthogonal`; `bends` MAY list points the route must pass through. `path` is the finished line, and readers draw it. When an attached item moves, editors MUST recompute `path`, also for a locked connector. If the item no longer exists, keep `path` and treat that end as free.

`start` and `end` are `none` (default), `arrow` (open), `triangle` (filled), `diamond`, `circle`, or `bar`. An unknown head is not drawn. The tip is at the end of the path and points along its final direction; at `start` it points against the initial direction. Heads have the color and line width of the stroke and are never dashed; the circle lies behind the tip. `triangle`, `diamond`, and `circle` are filled and also outlined; the others are lines. Pull the end of the line back by 0.8 × the length of a filled head, so that it does not blunt the tip. A connector path has exactly one `M`, at least one line or curve, and no `Z`. With s = 4 + 2.4 × line width: an arrow or triangle is s long, and s and 0.84 s wide; a diamond is 1.2 s long and 0.8 s wide; a circle has diameter 0.7 s; a bar is s wide.

### 8.3 Images

`{"type":"image","id":…,"frame":…,"rotation":0,"asset":"<name>","crop":[0,0,1,1],"opacity":1,"alt":"…"}`. `crop` is the visible part `[x, y, width, height]` as fractions of the original, stretched to fill `frame`. `frame` and `asset` are required; the other values shown are the defaults. The asset is a PNG or JPEG file; apply its EXIF orientation before `crop`.

### 8.4 Groups

`{"type":"group","id":…,"name":"…","items":[…]}`. The members are drawn in order at the group's place in the stack. Groups MAY contain any items, ink included, at most 16 levels deep. They do not change coordinates.

### 8.5 Unknown items

Preserve them. If there is a `frame`, readers SHOULD mark the place with a dashed outline.

## 9. Paths and dark pages

A **path** is SVG path data limited to absolute `M`, `L`, `Q`, `C`, and `Z`, with numbers separated by spaces or commas and no exponents. It begins with `M`, and every set of coordinates has its own letter.

Stored colors are for a light page. Readers decide whether to offer dark pages and how to convert colors for them, unless `paper` in `notebook.json` is `light`. Pages with an `asset` background SHOULD keep their stored colors. Export always uses stored colors.

## 10. Saving and merging

**Clocks.** Each place where an application edits a notebook has a random *device id* of 8 hexadecimal digits, for example one per device and notebook folder. A `clock` maps device ids to counters, which are integers from 0 to 2⁵³ − 1. Whoever changes a file MUST raise its own counter in that file, above every value it has used there before, the page's deletion mark included. A copied notebook gets a new `id` and a new device id before it is edited. Software also takes a new device id if it may have lost its own last version of a file, for example after a backup was restored, or when it edits a copy that rule 2 has made again. With the old id, its next edit could count as newer than one it has forgotten.

Clock A is *newer* than B if no counter is lower and at least one is higher (absent = 0). If each has a higher counter, or they are equal but the contents differ, the versions *conflict*.

**Saving.** Write new assets, then pages that did not exist before, then changed pages, then `notebook.json` if it changed, then remove the files of deleted pages. When content moves from one page to another, write the destination first. Replace each file atomically: write `.<file name>.<8 hexadecimal digits>.tmp` in the same folder, flush it to disk, and rename it over the original. A file with such a name that is more than an hour old is left over from an interrupted save; a younger one may still be in use. If a leftover file is complete, it can be the only copy of a version: merge it like a conflict file. If it is incomplete, it MAY be deleted.

Just before replacing or deleting a file, software MUST check that it is still the one it read. If not, a newer version has arrived: open it, merge, and save again. Where the file system can exchange two files atomically, software SHOULD do that and check what it got back, since a version can still arrive between a check and a replacement.

**Versions of these rules.** The rules below are version 1. Devices with older and newer software can meet the same conflict and settle it differently. Whoever settles a conflict in a page, or in `notebook.json`, MUST therefore set `merged` in that document to the version of the rules it follows. If two documents have equal clocks and different contents, and their `merged` differs (absent = 0), the one with the higher number is kept as it is. Both contain the same edits, so nothing is lost. If their `merged` is the same, the conflict is always settled by version 1, and the result keeps that number, or gets 1 if it was 0. All software MUST follow this paragraph, also for numbers it does not know. `merged` does not count as content: it is left out of hashes, and when two documents with the same contents meet, the higher number stays. A later version MUST NOT change when a page counts as deleted, or how the ids and clocks of copies are formed, because no number could settle a disagreement about those.

**Merging** combines two versions of the *same* notebook, for example the two sides of a sync conflict. It MUST NOT be applied to two notebooks that merely share an `id`. The result does not depend on which side is which, and doing it again changes no contents. With three or more versions the order of merging can decide which safe outcome is reached (for example, whether a page deleted by one device and edited by another survives), but devices that keep exchanging versions end with the same notebook:

1. **Pages.** A page only one version knows is kept. Otherwise the newer one is kept. If the two have the same contents apart from `conflictOf`, keep the newer one, or the one with the greater `conflictOf` if neither is newer, and give it the highest of each counter.
2. **Conflicting pages.** First try to **combine** them. This is possible if
   - the pages differ only in `id`, `conflictOf`, `clock`, `merged`, `erased`, and the strokes of their top-level ink layers,
   - no layer in which they differ has a damaged stroke id, or the same id twice, and `erased` is not damaged,
   - every stroke that both have is identical in both,
   - no stroke that only one of them has is in the `erased` of either, or in another top-level layer of either page under the same id,
   - and the new strokes are apart: the bounding box of each stroke only one page has is at least 6 points away, horizontally or vertically, from the box of each stroke only the other has. A stroke's box holds its control points, extended on all sides by half the largest `w` or `h`, and is then transformed. Masks are ignored. Compute in units of 1/2000 point: without a transform, all edges are then integers, and software agrees on strokes that are exactly 6 points apart. With a transform, compute the corners as (a·x + c·y) + 2000·e and (b·x + d·y) + 2000·f in this order, rounding to a double after each operation. A stroke whose `x`, `y`, `w`, or `h` is damaged is never apart from another.

   The result is the page with the greater hash (below), with the strokes only the other has inserted after the stroke they followed there, or at the bottom if there is none. It gets the highest of each counter, and the `erased` ids of both that are not in its ink layers.

   Otherwise both pages stay. Compare the SHA-256, in lowercase hexadecimal, of each page without `clock`, `merged`, `id`, and `conflictOf`, serialized by the JSON Canonicalization Scheme (RFC 8785). The page with the greater hash keeps the `id` and gets the highest of each counter. The other becomes a page of its own, with `conflictOf` set to the original, and as `id` the version 5 UUID with the original's `id` as namespace and the 64 hexadecimal digits of its own hash as name. In its clock, each device id is replaced by the first 8 hexadecimal digits of the SHA-256 of `<new id>/<device id>`; the counters stay, and if two names coincide, the higher counter is kept. Without this, an old version of the original could replace an edit made to the copy.

   First settle all pages that both versions have, and then add the copies that this makes. If there already is a page with the `id` of a copy, apply rules 1 and 2 to the two, and add the copies made by that in the same way.

   A copy can be listed in `pages` and missing, because a sync service has delivered the page that won before the copy. If one version still has the page that lost, whose hash gives the `id` of the copy, make the copy again, unless there is a deletion mark for it. Otherwise writing disappears until the copy arrives.
3. **Deletion.** A deletion mark has the clock of the deleted page, raised by whoever deleted it. Marks for the same page combine to the highest of each counter and, for each other field, the value whose RFC 8785 form is greater in UTF-8, which for `at` is the latest time. A page is deleted if its clock is equal to or older than the combined mark. There is one exception: if one version lists the page and has a mark with the same clock as the combined one, the page was recovered after that deletion, and its newer version has not arrived yet. Such a page is kept. Marks are never removed.
4. **Page list and settings.** Other files named `notebook*.json` with the same `id` are versions of `notebook.json`, for example from a sync service. The newer version wins. In a conflict, the one with the greater hash wins (computed without `clock`, `merged`, and `id`), followed by the bookmarks and tags that only the other has. It gets the highest of each counter.

   In either case the list then gets the pages that exist after rules 1 to 3 and the missing ones, and no others. Pages that are not in the winning list go after the page they followed in the other, or to the start if there is none. Pages in neither list go directly after the page in their `conflictOf`, or to the end; add them in the order of `conflictOf` and then `id`. Bookmarks for pages that are not listed are removed. A page list "kept as it is" because of its `merged` goes through this step too.
5. **Assets.** Keep those of both versions.

A page that is listed but not available is *missing*, not deleted, unless there is a mark for it and the exception in rule 3 does not apply. Should a newer version of a deleted page arrive later, it is recovered. Software MUST tell the person when both versions of a page were kept, and SHOULD keep the versions from before a combination for a while. It MUST NOT combine pages in any other way without asking.

## 11. Versions and validation

- A reader MUST refuse to *edit* a file whose major version it does not know, and SHOULD still show what it can. A higher minor version only adds optional fields and item types, which are preserved.
- Files migrate one at a time, when they are next saved.
- Treat every notebook as untrusted. A page or `notebook.json` is unreadable if it is empty, a symbolic link, damaged, larger than 64 MiB before or after unpacking, or if a required field of the document itself is missing or invalid. Ignore a stroke or item, and only that, if a required field is missing, if a field that is needed to draw it is not valid, if a coordinate is beyond ±1,000,000, a channel's length is not `n`, or an asset name does not match section 2. Never build a path from document contents without that check.
- One bad item does not invalidate a page, and one bad page does not invalidate a notebook. Show the rest, and make a page with ignored content read-only. Unknown fields, inks, and item types are not damage and do not count. Show a placeholder for a missing or altered asset; such a page stays editable.

The folder that contains this document also has files for testing other implementations:

- `examples/`: three notebooks. The second page of `Checkout Architecture.notetrove` is a canvas. `Conformance.notetrove` uses every feature, and its captions say what should be visible.
- `drawings/`: how each page of the examples should look.
- `merge-cases.jsonl`: pairs of notebooks and the result of merging them by the rules of section 10. Each line has the fields `name`, `a`, `b`, and `expected`.
- `schema/`: JSON Schemas for pages and page lists.
- `reference/`: a program in Python that checks notebooks, and functions that open, merge, and save them.

## 12. Extensions and derived data

`ext` on any object maps reverse-DNS names to private data. It MUST NOT hold anything a reader needs, and software that changes the object MUST remove extensions it does not understand from that object.

`com.apple.pencilkit` on a stroke MAY hold `renderState` (opaque state that keeps grain in place on a cut stroke) and `sizeW`, `sizeH` (channels with scale 100,000: raw point sizes, when they do not follow from `w` and `h`; `sizeH` is left out if it equals `sizeW`). Store them for every `reed`, `pencil`, `crayon`, and `watercolor` stroke, because PencilKit places the grain by the exact size.

`derived/` MAY contain `preview.png` (first page) and `text/<page id>.json`: `{"source": "<sha256 of the unpacked page file>", "engine": string, "text": string, "words": [{"text": string, "bounds": [x, y, width, height]}]}`. Ignore an entry whose `source` does not match. Software MAY delete this folder at any time and MUST ignore it when merging.

## Appendix A. PencilKit mapping

For implementers using PencilKit. *s* is the point size (`size.width` = `size.height`). The values were measured on iPadOS 27.

| `ink` | PencilKit ink | `w` | `h` |
|---|---|---|---|
| `pen`, `monoline` | pen, monoline | 2s − 4 | `w` |
| `fountain` | fountainPen | 2s − 4 | 0.25 `w` |
| `marker` | marker | 1.448 s | 0.238 `w` |
| `reed` | reed | 2 s | 0.1 `w` |
| `pencil`, `crayon` | pencil, crayon | 1.7 s | `w` |
| `watercolor` | watercolor | 1.65 s | `w` |

`angle` is `azimuth`, `spread` is `secondaryScale`, `jitter` is `lateralJitter`, `wet` is `renderGroupID`, `seed` is `randomSeed`. A stroke's `id` is the first 8 digits of PencilKit's UUID; when reading, append `-0000-4000-8000-000000000000`. `w` is at least 0.25; when a size does not survive the round trip, store `sizeW` and `sizeH`.
