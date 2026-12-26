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
LARGEST_PAGE = 20_000

STROKE_ID = re.compile(r"[0-9a-f]{8}")
ASSET_NAME = re.compile(r"([0-9a-f]{64})\.[a-z0-9]{1,8}")
COLOR = re.compile(r"#[0-9A-F]{8}")
NUMBER = r"-?[0-9]+(?:\.[0-9]+)?"


def path_command(letters, count):
    return rf"[{letters}]\s*{NUMBER}(?:[\s,]+{NUMBER}){{{count - 1}}}\s*"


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
    if mask is not None and not (isinstance(mask, dict) and matches(PATH, mask.get("d"))):
        report.error(place, "mask is not a valid path")


def check_connector_end(name, end, item_ids, place, report):
    if not isinstance(end, dict) or "item" not in end:
        if not isinstance(end, dict) or not are_numbers(end.get("point"), 2):
            report.error(place, f"{name} needs an item or a point")
    elif not are_numbers(end.get("at"), 2) or not all(0 <= v <= 1 for v in end["at"]):
        report.error(place, f"{name} needs a position from 0 to 1")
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


def check_shape(shape, place, report):
    if shape.get("kind") not in SHAPES:
        report.warn(place, f"unknown shape {shape.get('kind')!r}, draw its frame")


def check_connector(connector, place, report):
    if not matches(PATH, connector.get("path")):
        report.error(place, "path is not valid")
    if not isinstance(connector.get("stroke"), dict):
        report.error(place, "stroke is missing")


ITEM_CHECKS = {"ink": check_layer, "text": check_text, "shape": check_shape, "connector": check_connector}


def check_item(item, item_ids, place, report):
    kind = item.get("type")
    if kind not in ITEM_TYPES:
        report.warn(place, "unknown type of item, keep it")
    if kind in ("text", "image", "shape") and not are_numbers(item.get("frame"), 4):
        report.error(place, "frame needs four numbers")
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
    background = page.get("background", {}).get("asset")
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
    size = page.get("size")
    if not are_numbers(size, 2) or min(size) <= 0 or max(size) > LARGEST_PAGE:
        report.error(place, "size must be two numbers above 0 and at most 20000")
    if page.get("background", {}).get("pattern", {}).get("spacing", 24) < 1:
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
