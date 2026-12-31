"""Checks a notebook against the specification.

Errors mean that something is damaged or missing. Warnings mean that a reader can go on.
"""

import hashlib
import re
from dataclasses import dataclass, field
from pathlib import Path

from .documents import UUID, FormatError, is_integer, load, page_files
from .ink import LARGEST_VALUE, MOST_POINTS, REQUIRED, SCALES, channel_steps

INKS = {"pen", "monoline", "fountain", "reed", "marker", "pencil", "crayon", "watercolor"}
ITEM_TYPES = {"ink", "text", "image", "shape", "connector", "group"}
SHAPES = {"rectangle", "ellipse", "triangle", "diamond", "polygon", "polyline"}
DEEPEST_GROUP = 16
TEXT_SIZES = (0.1, 10_000)
LINE_BREAK = re.compile("[\n\r\v\f\x85\u2028\u2029]")

STROKE_ID = re.compile(r"[0-9a-f]{8}")
ASSET_NAME = re.compile(r"([0-9a-f]{64})\.[a-z0-9]{1,8}")
COLOR = re.compile(r"#[0-9A-F]{8}")
NUMBER = r"-?[0-9]+(?:\.[0-9]+)?"


def path_command(letters, count):
    return rf"[{letters}]\s*{NUMBER}(?:(?:\s*,\s*|\s+){NUMBER}){{{count - 1}}}\s*"


PATH = re.compile(
    rf"\s*{path_command('M', 2)}"
    rf"(?:{path_command('ML', 2)}|{path_command('Q', 4)}|{path_command('C', 6)}|Z\s*)*"
)


@dataclass
class Report:
    errors: list = field(default_factory=list)
    warnings: list = field(default_factory=list)

    def error(self, place, message):
        self.errors.append(f"{place}: {message}")

    def warn(self, place, message):
        self.warnings.append(f"{place}: {message}")


def matches(pattern, value):
    return isinstance(value, str) and pattern.fullmatch(value) is not None


def is_path(value):
    return matches(PATH, value) and all(abs(float(n)) <= LARGEST_VALUE for n in re.findall(NUMBER, value))


def are_numbers(value, count):
    return (
        isinstance(value, list)
        and len(value) == count
        and all(isinstance(v, (int, float)) and not isinstance(v, bool) for v in value)
        and all(abs(v) <= LARGEST_VALUE for v in value)
    )


def all_items(items, depth=0):
    """Every item from bottom to top, including the members of groups."""
    if depth > DEEPEST_GROUP:
        raise FormatError("groups are nested too deeply")
    for item in items:
        yield item
        if isinstance(item, dict) and item.get("type") == "group":
            yield from all_items(item.get("items", []), depth + 1)


def strokes_of(item):
    is_layer = item.get("type") == "ink" and isinstance(item.get("strokes"), list)
    return item["strokes"] if is_layer else []


def check_stroke(stroke, place, report):
    if not isinstance(stroke, dict) or not matches(STROKE_ID, stroke.get("id")):
        report.error(place, "a stroke has no valid id")
        return
    place = f"{place}, stroke {stroke['id']}"
    count = stroke.get("n")
    if not is_integer(count) or not 1 <= count <= MOST_POINTS:
        report.error(place, "n is out of range")
        return
    if stroke.get("ink") not in INKS:
        report.warn(place, f"unknown ink {stroke.get('ink')!r}, draw it as pen")
    if not matches(COLOR, stroke.get("color")):
        report.error(place, "color must be #RRGGBBAA")
    for name in SCALES:
        if (name in stroke or name in REQUIRED) and channel_steps(stroke, name) is None:
            report.error(place, f"{name} must be one integer or {count} integers, within range")
    if "transform" in stroke and not are_numbers(stroke["transform"], 6):
        report.error(place, "transform needs six numbers")
    mask = stroke.get("mask")
    if mask is not None and not (isinstance(mask, dict) and is_path(mask.get("d"))):
        report.error(place, "mask is not a valid path")


def check_connector_end(name, end, item_ids, place, report):
    if not isinstance(end, dict) or "item" not in end:
        if not isinstance(end, dict) or not are_numbers(end.get("point"), 2):
            report.error(place, f"{name} needs an item or a point")
    elif not are_numbers(end.get("at"), 2) or not all(0 <= v <= 1 for v in end["at"]):
        report.error(place, f"{name} needs a position from 0 to 1")
    elif not matches(UUID, end["item"]):
        report.error(place, f"{name} needs the id of an item")
    elif end["item"] not in item_ids:
        report.warn(place, f"{name} refers to a missing item, keep the stored path")


def check_layer(layer, place, report):
    if not isinstance(layer.get("strokes"), list):
        report.error(place, "strokes is missing")
    for stroke in strokes_of(layer):
        check_stroke(stroke, place, report)


def check_text(text, place, report):
    if not isinstance(text.get("paragraphs"), list):
        report.error(place, "paragraphs is missing")


def is_number(value, lowest, highest=LARGEST_VALUE):
    return are_numbers([value], 1) and lowest <= value <= highest


def is_line(line, count):
    if not isinstance(line, dict) or not all(is_integer(line.get(name)) for name in ("p", "from", "to")):
        return False
    if not are_numbers([line.get(name) for name in ("x", "baseline", "width")], 3):
        return False
    if not isinstance(line.get("marker", ""), str):
        return False
    return 0 <= line["p"] < count and is_number(line.get("size", 15), *TEXT_SIZES)


def is_complete(text, lines):
    """Whether every character is in one line. Only spaces at which a line was broken are in none."""
    position = 0
    for line in lines:
        if not position <= line["from"] <= line["to"] <= len(text) or text[position : line["from"]].strip():
            return False
        if line["width"] <= 0 and text[line["from"] : line["to"]].strip():
            return False
        position = line["to"]
    return not text[position:].strip()


def is_label(label):
    paragraphs, lines = label["paragraphs"], label["lines"]
    if not isinstance(paragraphs, list) or not isinstance(lines, list):
        return False
    runs = [[run["text"] for run in paragraph["runs"]] for paragraph in paragraphs]
    if any(not isinstance(text, str) or LINE_BREAK.search(text) for texts in runs for text in texts):
        return False
    if not all(is_line(line, len(runs)) for line in lines):
        return False
    lines_of = [[] for _ in runs]
    for line in lines:
        lines_of[line["p"]].append(line)
    return (
        all(is_complete("".join(run), lines) for run, lines in zip(runs, lines_of, strict=True))
        and is_number(label.get("size", 15), *TEXT_SIZES)
        and matches(COLOR, label.get("color", "#000000FF"))
    )


def check_label(item, place, report):
    """Text in a shape or on a connector. Nobody could see a part of it that is in no line."""
    try:
        is_valid = "text" not in item or is_label(item["text"])
    except (KeyError, TypeError, AttributeError):
        is_valid = False
    if not is_valid:
        report.error(place, "text needs paragraphs and lines that fit them")


def check_line_style(item, place, report):
    style = item.get("stroke")
    if (
        not isinstance(style, dict)
        or not is_number(style.get("width"), 0)
        or not matches(COLOR, style.get("color"))
    ):
        report.error(place, "stroke needs a color and a width")


def are_points(value, least, largest=LARGEST_VALUE, lowest=-LARGEST_VALUE):
    return (
        isinstance(value, list)
        and len(value) >= least
        and all(are_numbers(point, 2) and all(lowest <= n <= largest for n in point) for point in value)
    )


def check_shape(shape, place, report):
    kind = shape.get("kind")
    if not isinstance(kind, str):
        report.error(place, "kind is missing")
    elif kind not in SHAPES:
        report.warn(place, f"unknown shape {kind!r}, mark its frame")
        return
    if are_numbers(shape.get("frame"), 4) and min(shape["frame"][2:]) < 0:
        report.error(place, "frame has a negative size")
    if kind in ("polygon", "polyline") and not are_points(shape.get("points"), 2, 1, 0):
        report.error(place, "points needs at least two pairs of numbers from 0 to 1")
    if kind == "rectangle" and not is_number(shape.get("radius", 0), 0):
        report.error(place, "radius is out of range")
    if not is_number(shape.get("rotation", 0), -LARGEST_VALUE):
        report.error(place, "rotation is out of range")
    if "stroke" in shape:
        check_line_style(shape, place, report)
    if "fill" in shape and not (
        isinstance(shape["fill"], dict) and matches(COLOR, shape["fill"].get("color"))
    ):
        report.error(place, "fill needs a color")
    check_label(shape, place, report)


def check_connector(connector, place, report):
    path = connector.get("path")
    if not is_path(path) or path.count("M") != 1 or "Z" in path or not set("LQC").intersection(path):
        report.error(place, "path is not one line")
    if not are_points(connector.get("bends", []), 0):
        report.error(place, "bends must be pairs of numbers")
    check_line_style(connector, place, report)
    check_label(connector, place, report)


ITEM_CHECKS = {"ink": check_layer, "text": check_text, "shape": check_shape, "connector": check_connector}


def check_item(item, item_ids, place, report):
    kind = item.get("type")
    if kind not in ITEM_TYPES:
        report.warn(place, "unknown type of item, keep it")
    if kind in ("text", "image", "shape") and not are_numbers(item.get("frame"), 4):
        report.error(place, "frame needs four numbers")
    if kind == "group" and not isinstance(item.get("items"), list):
        report.error(place, "items is missing")
    if kind in ITEM_CHECKS:
        ITEM_CHECKS[kind](item, place, report)
    if kind == "connector":
        for name in ("from", "to"):
            check_connector_end(name, item.get(name), item_ids, place, report)


def check_ids(items, place, report):
    """Reports ids that are missing or used twice. Returns the ids of items and of strokes."""
    item_ids, stroke_ids = set(), set()
    for item in items:
        if not isinstance(item, dict) or not matches(UUID, item.get("id")):
            report.error(place, "an item has no valid id")
            continue
        if item["id"] in item_ids:
            report.error(place, f"two items have the id {item['id']}")
        item_ids.add(item["id"])
        for stroke in strokes_of(item):
            stroke_id = stroke.get("id") if isinstance(stroke, dict) else None
            if stroke_id in stroke_ids:
                report.error(place, f"two strokes have the id {stroke_id}")
            stroke_ids.add(stroke_id)
    return item_ids, stroke_ids


def check_erased(page, stroke_ids, place, report):
    erased = page.get("erased", [])
    if not isinstance(erased, list) or not all(matches(STROKE_ID, i) for i in erased):
        report.error(place, "erased must be a list of stroke ids")
        return
    for stroke_id in sorted(stroke_ids.intersection(erased)):
        report.error(place, f"stroke {stroke_id} is on the page and listed as erased")


def used_assets(page, items):
    names = [item.get("asset") for item in items if item.get("type") == "image"]
    background = None if page.get("canvas") is True else page.get("background", {}).get("asset")
    return names + ([background.get("file")] if background is not None else [])


def check_page(page, place, report, assets=None):
    """Checks one page. `assets` are the names of the files that exist, if they are known."""
    try:
        check_contents(page, place, report, assets)
    except FormatError as error:
        report.error(place, str(error))
    except (KeyError, TypeError, AttributeError) as error:
        report.error(place, f"unexpected structure: {error!r}")


def check_contents(page, place, report, assets):
    is_canvas = page.get("canvas") is True
    if not is_canvas and page.get("background", {}).get("pattern", {}).get("spacing", 24) < 1:
        report.error(place, "the spacing of the pattern must be at least 1")

    items = list(all_items(page["items"]))
    item_ids, stroke_ids = check_ids(items, place, report)
    check_erased(page, stroke_ids, place, report)
    valid = [item for item in items if isinstance(item, dict)]
    for item in valid:
        check_item(item, item_ids, f"{place}, {item.get('type')} {item.get('id')}", report)
    for name in used_assets(page, valid):
        if not matches(ASSET_NAME, name):
            report.error(place, f"invalid asset name {name!r}")
        elif assets is not None and name not in assets:
            report.error(place, f"asset {name} is missing")


def check_assets(package, report):
    """Returns the names of the assets that are intact."""
    intact = set()
    for path in sorted(package.glob("assets/*")):
        match = ASSET_NAME.fullmatch(path.name)
        if match is None or path.is_symlink():
            report.warn(f"assets/{path.name}", "unexpected file, leave it alone")
        elif hashlib.sha256(path.read_bytes()).hexdigest() != match[1]:
            report.error(f"assets/{path.name}", "the contents don't match the name")
        else:
            intact.add(path.name)
    return intact


def check_page_list(package, report):
    """Returns the ids of the listed pages and of the deleted ones."""
    try:
        page_list = load(package / "notebook.json", "notetrove")
    except (FormatError, OSError) as error:
        report.error("notebook.json", str(error))
        return [], {}
    return page_list["pages"], page_list.get("deletedPages", {})


def check_page_file(path, page_id, place, assets, report):
    try:
        page = load(path, "notetrove-page")
        if page["id"] != page_id:
            report.error(place, "its id doesn't match the file name")
        check_page(page, place, report, assets)
    except (FormatError, OSError) as error:
        report.error(place, str(error))


def check_notebook(package):
    package, report = Path(package), Report()
    listed, deleted = check_page_list(package, report)
    assets = check_assets(package, report)
    named, others = page_files(package)
    for path in others:
        report.warn(f"pages/{path.name}", "another version of a page, merge it")
    for page_id in listed:
        if page_id not in named:
            report.error(f"page {page_id}", "listed but missing, so it is lost or not downloaded")

    for page_id, paths in named.items():
        place = f"page {page_id}"
        if len(paths) > 1:
            report.warn(place, "stored both plain and compressed, merge the two")
        if page_id not in listed:
            state = "deleted" if page_id in deleted else "not listed"
            report.warn(place, f"{state}, but its file exists")
        for path in paths:
            check_page_file(path, page_id, place, assets, report)
    return report
