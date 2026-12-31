import gzip
import json
import random
import shutil
import tempfile
import unittest
from pathlib import Path

from notetrove.documents import FormatError, canonical_json, document_text, load, pack, read_number
from notetrove.validation import check_notebook

EXAMPLES = Path(__file__).resolve().parents[2] / "examples"
LECTURE = EXAMPLES / "Distributed Systems.notetrove"

TEXT = {"type": "text", "id": "eeeeeeee-0000-4000-8000-000000000001", "frame": [0, 0, 9, 9], "paragraphs": []}
SHAPE = {
    "type": "shape",
    "id": "aaaaaaaa-0000-4000-8000-000000000093",
    "kind": "rectangle",
    "frame": [0, 0, 100, 50],
    "stroke": {"color": "#000000FF", "width": 1},
}
CONNECTOR = {
    "type": "connector",
    "id": "eeeeeeee-0000-4000-8000-000000000002",
    "from": {"point": [0, 0]},
    "to": {"point": [9, 0]},
    "stroke": {"color": "#33415CFF", "width": 1.5},
    "path": "M0 0 L 4.5,0 C5 1 6 -1 9 0",
}


def first_stroke(page):
    return page["items"][-1]["strokes"][0]


class ExampleTests(unittest.TestCase):
    def test_examples_are_valid(self):
        for package in EXAMPLES.glob("*.notetrove"):
            report = check_notebook(package)
            self.assertEqual(report.errors, [], package.name)

    def test_the_unknown_item_in_the_conformance_page_is_a_warning(self):
        report = check_notebook(EXAMPLES / "Conformance.notetrove")
        self.assertEqual(len(report.warnings), 1)

    def test_rewriting_an_example_changes_nothing(self):
        for path in [*EXAMPLES.rglob("*.json"), *EXAMPLES.rglob("*.json.gz")]:
            is_page = path.parent.name == "pages"
            document = load(path, "notetrove-page" if is_page else "notetrove")
            self.assertEqual(pack(document, path.suffix == ".gz"), path.read_bytes(), path.name)


class DocumentTests(unittest.TestCase):
    def test_numbers_survive_rewriting(self):
        for number in (0.0004, 1e-7, 123456.789012, -0.1, 1 / 3, 2**53, 1e20):
            self.assertEqual(json.loads(document_text({"value": number}))["value"], number)

    def test_whole_numbers_are_integers_however_they_are_written(self):
        for text in ("7", "7.0", "70e-1"):
            self.assertIsInstance(read_number(text), int)
        self.assertEqual(read_number("12345678901234567890"), 12345678901234567168)

    def test_canonical_json(self):
        for value, text in (
            (333333333.33333329, "333333333.3333333"),
            (1e30, "1e+30"),
            (4.50, "4.5"),
            (2e-3, "0.002"),
            (1e-27, "1e-27"),
            (-0.0, "0"),
            (1e21, "1e+21"),
            (1e20, "100000000000000000000"),
            (1000000000000000100, "1000000000000000100"),
            (2**53, "9007199254740992"),
            (0.000001, "0.000001"),
            (1e-7, "1e-7"),
            ({"\u20ac": 1, "\r": 2, "\U0001f600": 3}, '{"\\r":2,"\u20ac":1,"\U0001f600":3}'),
            ([True, None, "\u000f"], '[true,null,"\\u000f"]'),
        ):
            self.assertEqual(canonical_json(value), text)


class DamageTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.package = Path(folder.name) / "Notes.notetrove"
        shutil.copytree(LECTURE, self.package)
        first = load(self.package / "notebook.json", "notetrove")["pages"][0]
        self.path = self.package / "pages" / f"{first}.json.gz"
        self.original = self.path.read_bytes()

    def errors_after(self, change):
        page = json.loads(gzip.decompress(self.original))
        change(page)
        self.path.write_bytes(gzip.compress(json.dumps(page).encode()))
        return check_notebook(self.package).errors

    def test_an_empty_file_is_not_a_blank_page(self):
        self.path.write_bytes(b"")
        with self.assertRaises(FormatError):
            load(self.path, "notetrove-page")

    def test_damaged_archives(self):
        too_large = gzip.compress(b" " * (65 * 1024 * 1024))
        longer = self.original + self.original
        for data in (self.original[:-20], self.original[:40], b"\x1f\x8b" + b"x" * 50, too_large, longer):
            self.path.write_bytes(data)
            with self.assertRaises(FormatError):
                load(self.path, "notetrove-page")

    def test_invalid_json(self):
        start = '{"format":"notetrove-page","version":"0.1"'
        for name, text in {
            "not a number": start + ',"x":NaN}',
            "a number that is too large": start + ',"x":1e999}',
            "nested too deeply": "[" * 200_000,
            "the same key twice": '{"format":"notetrove-page",' + start[1:] + "}",
            "another version": start.replace("0.1", "9.0") + "}",
            "a list": "[]",
        }.items():
            with self.subTest(name):
                self.path.write_bytes(gzip.compress(text.encode()))
                with self.assertRaises(FormatError):
                    load(self.path, "notetrove-page")

    def test_invalid_contents(self):
        changes = {
            "channel too short": lambda p: first_stroke(p)["x"].pop(),
            "text as a channel": lambda p: first_stroke(p).update(w="wide"),
            "coordinate out of range": lambda p: first_stroke(p)["x"].__setitem__(0, 10**12),
            "width out of range": lambda p: first_stroke(p).update(w=10**12),
            "no points": lambda p: first_stroke(p).update(n=0),
            "true as a number": lambda p: first_stroke(p).update(n=True),
            "markup in a path": lambda p: first_stroke(p).update(mask={"d": "M0 0<script>"}),
            "path outside the notebook": lambda p: p["items"][1].update(asset="../../../etc/passwd"),
            "the same item twice": lambda p: p["items"].append(p["items"][0]),
            "text as items": lambda p: p.update(items="none"),
            "a number as an item": lambda p: p["items"].append(7),
            "a size of zero": lambda p: p.update(size=[0, 0]),
            "no size": lambda p: p.pop("size"),
            "no size and not a canvas": lambda p: [p.pop("size"), p.update(canvas="yes")],
            "a huge size": lambda p: p.update(size=[1, 20_001]),
            "another id": lambda p: p.update(id="aaaaaaaa-0000-4000-8000-000000000001"),
            "no clock": lambda p: p.pop("clock"),
            "a negative counter": lambda p: p.update(clock={"aaaaaaaa": -1}),
            "a huge counter": lambda p: p.update(clock={"aaaaaaaa": 2**53}),
            "a layer without strokes": lambda p: p["items"][-1].update(strokes=None),
            "text without paragraphs": lambda p: p["items"].append({**TEXT, "paragraphs": None}),
            "a path that starts with a line": lambda p: p["items"].append({**CONNECTOR, "path": "L0 0"}),
            "a path with a number too few": lambda p: p["items"].append({**CONNECTOR, "path": "M0 0 Q1 1 2"}),
            "a connector without a stroke": lambda p: p["items"].append({**CONNECTOR, "stroke": None}),
            "a stroke that is erased and present": lambda p: p.update(erased=[first_stroke(p)["id"]]),
        }
        for name, change in changes.items():
            with self.subTest(name):
                self.assertNotEqual(self.errors_after(change), [])

    def test_a_canvas_has_nothing_but_a_color(self):
        background = {
            "color": "#112233FF",
            "pattern": {"kind": "dots", "spacing": 0},
            "asset": {"file": "gone.pdf"},
        }
        self.assertEqual(self.errors_after(lambda p: p.update(canvas=True, background=background)), [])
        self.assertNotEqual(self.errors_after(lambda p: p.update(background=background)), [])

    def test_valid_items_are_accepted(self):
        self.assertEqual(self.errors_after(lambda page: page["items"].extend([TEXT, CONNECTOR])), [])

    def test_invalid_shapes(self):
        line = {"p": 0, "from": 0, "to": 3, "x": 0, "baseline": 0, "width": 20}
        label = {"paragraphs": [{"runs": [{"text": "Box"}]}], "lines": [line]}
        valid = {**SHAPE, "radius": 4, "rotation": -15, "fill": {"color": "#FFFFFFFF"}, "text": label}
        self.assertEqual(self.errors_after(lambda page: page["items"].append(valid)), [])
        for changes in (
            {"kind": None},
            {"kind": "polygon"},
            {"kind": "polyline", "points": [[0, 0], [1]]},
            {"radius": -1},
            {"rotation": "left"},
            {"stroke": {"color": "#000000FF"}},
            {"stroke": {"color": "red", "width": 1}},
            {"stroke": None},
            {"fill": {}},
            {"text": 1},
            {"text": {"paragraphs": label["paragraphs"]}},
            {"text": {**label, "size": 0}},
            {"text": {**label, "color": "red"}},
            {"text": {**label, "lines": [{**line, "to": 4}]}},
            {"text": {**label, "lines": [{**line, "to": 2}]}},
            {"text": {**label, "lines": []}},
            {"text": {**label, "lines": {}}},
            {"text": {**label, "lines": [{**line, "width": 0}]}},
            {"text": {**label, "lines": [{**line, "size": 1e300}]}},
            {"text": {**label, "paragraphs": [{"runs": [{"text": "Box\n"}]}]}},
            {"text": {**label, "lines": [{**line, "marker": 1}]}},
            {"frame": [0, 0, -1, 1]},
            {"text": {**label, "paragraphs": [{"runs": [{"text": ["B", "o", "x"]}]}]}},
            {"kind": "polygon", "points": [[0, 0], [3, 1]]},
            {"text": {**label, "lines": [{**line, "p": 1}]}},
            {"text": {**label, "lines": [{**line, "x": None}]}},
            {"text": {**label, "lines": [7]}},
        ):
            with self.subTest(changes):
                shape = {**SHAPE, **changes}
                self.assertNotEqual(
                    self.errors_after(lambda page, item=shape: page["items"].append(item)), []
                )

    def test_invalid_connectors_and_groups(self):
        for changes in (
            {"bends": [[1]]},
            {"path": "M0 0"},
            {"path": "M0 0 L1 1 Z"},
            {"path": "M0 0 L1 1 M2 2 L3 3"},
            {"path": "M0,,0 L1 1"},
            {"path": "M0 0 L1000001 0"},
            {"to": {"item": "bad", "at": [0, 0]}},
            {"type": "group"},
            {"type": "group", "items": {}},
        ):
            with self.subTest(changes):
                item = {**CONNECTOR, **changes}
                self.assertNotEqual(self.errors_after(lambda page, i=item: page["items"].append(i)), [])

    def test_a_second_file_of_a_page_is_checked_too(self):
        self.path.with_suffix("").write_text("{}")
        self.assertNotEqual(check_notebook(self.package).errors, [])

    def test_invalid_page_lists(self):
        path = self.package / "notebook.json"
        page_list = load(path, "notetrove")
        page_id = page_list["pages"][0]
        for changes in (
            {"pages": None},
            {"pages": ["1"]},
            {"pages": [page_id, page_id]},
            {"deletedPages": []},
            {"deletedPages": {page_id: {}}},
            {"deletedPages": {"1": {"clock": {}}}},
        ):
            with self.subTest(changes):
                path.write_text(json.dumps({**page_list, **changes}))
                with self.assertRaises(FormatError):
                    load(path, "notetrove")

    def test_unknown_fields_are_allowed(self):
        self.assertEqual(self.errors_after(lambda page: page.update(future=1)), [])

    def test_random_damage_never_stops_the_check(self):
        numbers, text = random.Random(3), gzip.decompress(self.original)
        for _ in range(60):
            data = bytearray(text)
            for _ in range(numbers.randint(1, 5)):
                data[numbers.randrange(len(data))] = numbers.randrange(256)
            self.path.write_bytes(gzip.compress(bytes(data)))
            check_notebook(self.package)

    def test_a_changed_asset_is_reported(self):
        asset = next((self.package / "assets").iterdir())
        asset.write_bytes(asset.read_bytes() + b"x")
        self.assertTrue(any("don't match" in error for error in check_notebook(self.package).errors))
