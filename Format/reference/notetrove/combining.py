"""Combining two versions of a page to which both sides only added strokes. See section 10, rule 2."""

from collections import Counter

from .documents import DEVICE_ID as STROKE_ID
from .documents import canonical_json, is_integer
from .ink import channel_steps

UNITS_PER_POINT = 2000
GAP = 6 * UNITS_PER_POINT
VERSION_FIELDS = ("id", "conflictOf", "clock", "merged")


def without(document, *fields):
    return {key: value for key, value in document.items() if key not in fields}


def are_same(one, two):
    """Python considers true and 1 equal, and the format doesn't."""
    return one == two and canonical_json(one) == canonical_json(two)


def weave(first, second):
    """The order of `first`, with entries that only `second` has placed after the entry they follow there."""
    order, known, previous = list(first), set(first), None
    for entry in second:
        if entry not in known:
            order.insert(order.index(previous) + 1 if previous else 0, entry)
            known.add(entry)
        previous = entry
    return order


def bounds(stroke):
    """The edges of a finished stroke without its mask, or None if it is damaged.

    In units of 1/2000 point the edges are integers unless the stroke has a transform. All
    implementations therefore agree on strokes that are exactly 6 points apart.
    """
    channels = [channel_steps(stroke, name) for name in ("x", "y", "w", "h")]
    if not all(channels):
        return None
    x, y, w, h = channels
    half = max(w + h)
    left, right = 20 * min(x) - half, 20 * max(x) + half
    top, bottom = 20 * min(y) - half, 20 * max(y) + half
    if "transform" not in stroke:
        return left, top, right, bottom
    transform = stroke["transform"]
    if not isinstance(transform, list) or len(transform) != 6:
        return None
    if not all(isinstance(number, float) or is_integer(number) for number in transform):
        return None
    a, b, c, d, e, f = map(float, transform)
    corners = [(px, py) for px in (left, right) for py in (top, bottom)]
    x = [a * px + c * py + e * UNITS_PER_POINT for px, py in corners]
    y = [b * px + d * py + f * UNITS_PER_POINT for px, py in corners]
    return min(x), min(y), max(x), max(y)


def are_apart(first, second):
    if first is None or second is None:
        return False
    return (
        first[2] + GAP <= second[0]
        or second[2] + GAP <= first[0]
        or first[3] + GAP <= second[1]
        or second[3] + GAP <= first[1]
    )


def is_stroke_id(value):
    return isinstance(value, str) and STROKE_ID.fullmatch(value) is not None


def erased_ids(page):
    """None if the list is damaged."""
    erased = page.get("erased", [])
    return set(erased) if isinstance(erased, list) and all(map(is_stroke_id, erased)) else None


def is_ink(item):
    return isinstance(item, dict) and item.get("type") == "ink"


def strokes_by_id(layer):
    """None if an id is invalid or used twice, because combining could then lose a stroke."""
    strokes = layer.get("strokes")
    if not isinstance(strokes, list):
        return None
    by_id = {}
    for stroke in strokes:
        stroke_id = stroke.get("id") if isinstance(stroke, dict) else None
        if not is_stroke_id(stroke_id) or stroke_id in by_id:
            return None
        by_id[stroke_id] = stroke
    return by_id


def combine_layers(first, second):
    """The combined ink layer and the strokes that only one side has, or None if they can't be combined."""
    if not are_same(without(first, "strokes"), without(second, "strokes")):
        return None
    ours, theirs = strokes_by_id(first), strokes_by_id(second)
    if ours is None or theirs is None:
        return None
    if not all(are_same(ours[i], theirs[i]) for i in ours.keys() & theirs.keys()):
        return None
    strokes = {**theirs, **ours}
    layer = {**first, "strokes": [strokes[i] for i in weave(ours, theirs)]}
    only_ours = [stroke for i, stroke in ours.items() if i not in theirs]
    only_theirs = [stroke for i, stroke in theirs.items() if i not in ours]
    return layer, only_ours, only_theirs


def combine(first, second):
    """The first page with the strokes of both versions, or None if they can't be combined safely."""
    ignored = (*VERSION_FIELDS, "items", "erased")
    if not are_same(without(first, *ignored), without(second, *ignored)):
        return None
    if len(first["items"]) != len(second["items"]):
        return None

    items, ours, theirs = [], [], []
    for one, two in zip(first["items"], second["items"], strict=True):
        if are_same(one, two):
            items.append(one)
        elif is_ink(one) and is_ink(two) and (combined := combine_layers(one, two)):
            items.append(combined[0])
            ours += combined[1]
            theirs += combined[2]
        else:
            return None

    if erased_ids(first) is None or erased_ids(second) is None:
        return None
    erased = erased_ids(first) | erased_ids(second)
    added = {stroke["id"] for stroke in ours + theirs}
    present = [i for item in items if is_ink(item) for i in strokes_by_id(item) or {}]
    if erased & added or any(count > 1 and i in added for i, count in Counter(present).items()):
        return None
    our_bounds, their_bounds = [bounds(stroke) for stroke in ours], [bounds(stroke) for stroke in theirs]
    if not all(are_apart(one, two) for one in our_bounds for two in their_bounds):
        return None

    page = {**without(first, "erased"), "items": items}
    if gone := sorted(erased.difference(present)):
        page["erased"] = gone
    return page
