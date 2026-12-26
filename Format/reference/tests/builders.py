"""Small notebooks for tests."""

import copy

from notetrove.clocks import advance
from notetrove.merging import merge
from notetrove.store import OpenNotebook

NOTEBOOK = "cccccccc-0000-4000-8000-000000000001"
FIRST, SECOND, THIRD = (f"aaaaaaaa-0000-4000-8000-00000000000{n}" for n in (1, 2, 3))
LAYER = "dddddddd-0000-4000-8000-000000000001"


def device_id(letter):
    return letter * 8


def stroke(stroke_id, x, y, size=20, **changes):
    """A straight pen stroke, 2 points wide, from (x, y) to (x + size, y + size)."""
    return {
        "id": stroke_id,
        "ink": "pen",
        "color": "#000000FF",
        "n": 2,
        "x": [x * 100, size * 100],
        "y": [y * 100, size * 100],
        "w": 2000,
        **changes,
    }


def page(*strokes, page_id=FIRST, **changes):
    return {
        "format": "notetrove-page",
        "version": "0.1",
        "id": page_id,
        "clock": {},
        "size": [600, 800],
        "items": [{"type": "ink", "id": LAYER, "strokes": list(strokes)}],
        **changes,
    }


def notebook(*page_ids):
    page_list = {
        "format": "notetrove",
        "version": "0.1",
        "id": NOTEBOOK,
        "clock": {},
        "pages": list(page_ids),
        "deletedPages": {},
    }
    return OpenNotebook(page_list, {i: page(page_id=i) for i in page_ids})


def strokes(page):
    return page["items"][0]["strokes"]


def stroke_ids(page):
    return [stroke["id"] for stroke in strokes(page)]


def all_stroke_ids(notebook):
    return {stroke_id for page in notebook.pages.values() for stroke_id in stroke_ids(page)}


def with_strokes(page, new_strokes, **changes):
    return {**page, "items": [{**page["items"][0], "strokes": new_strokes}], **changes}


def write(notebook, page_id, letter, new_stroke):
    """Adds a stroke to a page as the given device."""
    page = notebook.pages[page_id]
    mark = notebook.page_list["deletedPages"].get(page_id, {"clock": {}})
    clock = advance(page["clock"], device_id(letter), mark["clock"])
    notebook.pages[page_id] = with_strokes(page, [*strokes(page), new_stroke], clock=clock)


def change_page_list(notebook, letter, **changes):
    clock = advance(notebook.page_list["clock"], device_id(letter))
    notebook.page_list = {**notebook.page_list, **changes, "clock": clock}


def exchange(devices, rules=None):
    """Every device merges what the others had at the same moment, as with a sync service.

    Merging one after the other would hide disagreements, because the second device would take over
    the result of the first.
    """
    before = copy.deepcopy(devices)
    for name in devices:
        for other in before:
            if other != name:
                version = {} if rules is None else {"rules": rules[name]}
                devices[name] = merge(devices[name], copy.deepcopy(before[other]), **version)
