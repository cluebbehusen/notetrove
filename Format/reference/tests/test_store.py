import copy
import itertools
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from notetrove.documents import FormatError, NewerVersionError, document_text, pack, parse
from notetrove.merging import Notebook, merge
from notetrove.store import ChangedError, OpenNotebook, delete_page, open_notebook, save

from .builders import (
    FIRST,
    SECOND,
    THIRD,
    all_stroke_ids,
    device_id,
    notebook,
    page,
    stroke,
    stroke_ids,
    with_strokes,
    write,
)

DELETED_AT = "2026-12-26T12:00:00Z"
LEFT = stroke("0000000a", 100, 100)
RIGHT = stroke("0000000b", 300, 100)
OVERLAPPING = stroke("0000000c", 105, 105)
OTHER_DEVICE = {"clock": {"bbbbbbbb": 1}}


class InterruptedSaveError(Exception):
    pass


class StoreTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.package = Path(folder.name) / "Notes.notetrove"
        save(self.package, notebook(FIRST, SECOND), [FIRST, SECOND])

    def file(self, name):
        return self.package / "pages" / name

    def page_file(self, page_id):
        return self.file(f"{page_id}.json.gz")

    def make_old(self, path):
        os.utime(path, (0, 0))

    def interrupt_everywhere(self, change, check):
        """Repeats a save, and stops it at a later step each time. Returns the number of steps."""
        for stop in itertools.count():
            for path in [p for p in self.package.rglob("*") if p.is_file()]:
                path.unlink()
            save(self.package, notebook(FIRST, SECOND), [FIRST, SECOND])
            steps = itertools.count()

            def at_step(name, steps=steps, stop=stop):
                if next(steps) == stop:
                    raise InterruptedSaveError(name)

            try:
                change(at_step)
            except InterruptedSaveError as interruption:
                check(open_notebook(self.package), str(interruption))
            else:
                check(open_notebook(self.package), "finished")
                return stop

    def test_saving_and_opening_again(self):
        opened = open_notebook(self.package)
        write(opened, FIRST, "a", LEFT)
        save(self.package, opened, [FIRST])
        again = open_notebook(self.package)
        self.assertEqual((again.pages, again.page_list, again.notes), (opened.pages, opened.page_list, []))

    def test_interrupting_a_save_never_loses_a_conflict(self):
        other = notebook(FIRST, SECOND)
        write(other, FIRST, "b", OVERLAPPING)

        def change(at_step):
            opened = open_notebook(self.package)
            write(opened, FIRST, "a", LEFT)
            save(self.package, opened, [FIRST])
            merged = merge(opened, other)
            result = OpenNotebook(merged.page_list, merged.pages, fingerprints=opened.fingerprints)
            save(self.package, result, list(merged.pages), at_step=at_step)

        def check(opened, moment):
            self.assertEqual(all_stroke_ids(merge(opened, other)), {LEFT["id"], OVERLAPPING["id"]}, moment)

        self.assertGreater(self.interrupt_everywhere(change, check), 8)

    def test_interrupting_a_save_never_loses_a_moved_stroke(self):
        def change(at_step):
            opened = open_notebook(self.package)
            write(opened, FIRST, "a", LEFT)
            save(self.package, opened, [FIRST])
            write(opened, SECOND, "a", LEFT)
            opened.pages[FIRST] = with_strokes(opened.pages[FIRST], [], clock={"aaaaaaaa": 2})
            save(self.package, opened, [SECOND, FIRST], at_step=at_step)

        def check(opened, moment):
            self.assertIn(LEFT["id"], all_stroke_ids(opened), moment)

        self.interrupt_everywhere(change, check)

    def test_a_newer_file_is_not_overwritten(self):
        opened = open_notebook(self.package)
        write(opened, FIRST, "a", LEFT)
        self.page_file(FIRST).write_bytes(pack(page(RIGHT, **OTHER_DEVICE)))
        with self.assertRaises(ChangedError):
            save(self.package, opened, [FIRST])
        merged = merge(opened, open_notebook(self.package))
        self.assertEqual(all_stroke_ids(merged), {LEFT["id"], RIGHT["id"]})

    def test_a_newer_file_is_not_deleted(self):
        opened = open_notebook(self.package)
        delete_page(opened, FIRST, device_id("a"), DELETED_AT)
        self.page_file(FIRST).write_bytes(pack(page(RIGHT, **OTHER_DEVICE)))
        with self.assertRaises(ChangedError):
            save(self.package, opened, removed=[FIRST])
        self.assertIn(RIGHT["id"], all_stroke_ids(open_notebook(self.package)))

    def test_a_deleted_page_is_removed(self):
        opened = open_notebook(self.package)
        delete_page(opened, FIRST, device_id("a"), DELETED_AT)
        save(self.package, opened, removed=[FIRST])
        self.assertFalse(self.page_file(FIRST).exists())
        self.assertEqual(open_notebook(self.package).page_list["pages"], [SECOND])

    def test_a_conflict_file_of_a_sync_service_is_merged(self):
        conflict = self.file(f"{FIRST} (conflicted copy).json.gz")
        conflict.write_bytes(pack(page(RIGHT, **OTHER_DEVICE)))
        opened = open_notebook(self.package)
        save(self.package, opened)
        self.assertFalse(conflict.exists())
        self.assertEqual(stroke_ids(open_notebook(self.package).pages[FIRST]), [RIGHT["id"]])

    def test_a_conflict_file_stays_if_its_page_changed_again(self):
        conflict = self.file(f"{FIRST} 2.json.gz")
        conflict.write_bytes(pack(page(RIGHT, **OTHER_DEVICE)))
        newer = page(RIGHT, LEFT, clock={"bbbbbbbb": 2})
        self.page_file(FIRST).write_bytes(pack(newer))
        opened = open_notebook(self.package)
        self.page_file(FIRST).write_bytes(pack(page()))
        save(self.package, opened)
        self.assertIn(RIGHT["id"], all_stroke_ids(open_notebook(self.package)))

    def test_a_second_page_list_is_merged(self):
        page_list = {**open_notebook(self.package).page_list, **OTHER_DEVICE, "pages": [SECOND, FIRST]}
        second = self.package / "notebook 2.json"
        second.write_text(document_text(page_list))
        save(self.package, open_notebook(self.package))
        self.assertEqual(open_notebook(self.package).page_list["pages"], [SECOND, FIRST])
        self.assertFalse(second.exists())

    def test_temporary_files(self):
        young, broken, complete = (self.file(f".{FIRST}.json.gz.{letter * 8}.tmp") for letter in "abc")
        for path in (young, broken):
            path.write_bytes(b"half")
        complete.write_bytes(pack(page(RIGHT, **OTHER_DEVICE)))
        self.make_old(broken)
        self.make_old(complete)
        save(self.package, open_notebook(self.package))
        self.assertEqual([p.exists() for p in (young, broken, complete)], [True, False, False])
        self.assertIn(RIGHT["id"], all_stroke_ids(open_notebook(self.package)))

    def test_unrelated_files_are_left_alone(self):
        names = (
            ".DS_Store",
            "notes.txt",
            ".journal.json.deadbeef.tmp",
            "pages/.other.tmp",
            "pages/draft.txt",
        )
        paths = [self.package / name for name in names]
        for path in paths:
            path.write_text("keep")
            self.make_old(path)
        save(self.package, open_notebook(self.package))
        self.assertTrue(all(path.read_text() == "keep" for path in paths))

    def test_missing_and_unreadable_pages_are_not_blank(self):
        self.page_file(FIRST).unlink()
        self.page_file(SECOND).write_bytes(b"")
        opened = open_notebook(self.package)
        self.assertEqual(opened.pages, {})
        self.assertEqual(opened.page_list["pages"], [FIRST, SECOND])
        self.assertEqual([note[0] for note in opened.notes], ["unreadable", "missing"])
        save(self.package, opened)
        self.assertEqual(self.page_file(SECOND).read_bytes(), b"")

    def test_a_partly_damaged_page_is_not_saved(self):
        damaged = page({**LEFT, "x": [1, 2, 3]})
        self.page_file(FIRST).write_bytes(pack(damaged))
        opened = open_notebook(self.package)
        self.assertEqual(opened.locked, {FIRST})
        with self.assertRaises(FormatError):
            save(self.package, opened, [FIRST])
        save(self.package, opened, [SECOND])

    def test_a_page_with_an_unexpected_structure_does_not_block_the_others(self):
        for damage in ({"background": None}, {"items": [self.nested_groups(20)]}):
            self.page_file(FIRST).write_bytes(pack(page(**damage)))
            opened = open_notebook(self.package)
            self.assertEqual(opened.locked, {FIRST})
            self.assertEqual(opened.pages.keys(), {FIRST, SECOND})

    def nested_groups(self, depth):
        items = [self.nested_groups(depth - 1)] if depth else []
        return {"type": "group", "id": f"eeeeeeee-0000-4000-8000-{depth:012x}", "items": items}

    def test_a_lost_page_list_is_rebuilt_read_only(self):
        (self.package / "notebook.json").unlink()
        opened = open_notebook(self.package)
        self.assertEqual(opened.page_list["pages"], [FIRST, SECOND])
        with self.assertRaises(FormatError):
            save(self.package, opened)

    def test_a_newer_version_is_not_opened(self):
        page_list = {**open_notebook(self.package).page_list, "version": "9.0"}
        (self.package / "notebook.json").write_text(document_text(page_list))
        with self.assertRaises(NewerVersionError):
            open_notebook(self.package)

    def test_an_unlisted_page_is_recovered(self):
        opened = open_notebook(self.package)
        self.page_file(THIRD).write_bytes(pack(page(LEFT, page_id=THIRD)))
        opened = open_notebook(self.package)
        self.assertEqual(opened.page_list["pages"], [FIRST, SECOND, THIRD])
        self.assertIn(("recovered", THIRD), opened.notes)

    def test_a_listed_page_with_a_deletion_mark_is_shown(self):
        opened = open_notebook(self.package)
        opened.page_list["deletedPages"] = {FIRST: {"clock": {"aaaaaaaa": 1}, "at": DELETED_AT}}
        save(self.package, opened)
        self.assertEqual(open_notebook(self.package).pages.keys(), {FIRST, SECOND})

    def test_a_copy_that_has_not_arrived_is_made_again(self):
        first, second = page(LEFT, clock={"aaaaaaaa": 1}), page(OVERLAPPING, **OTHER_DEVICE)
        merged = merge(notebook(FIRST), notebook(FIRST))
        merged.pages[FIRST] = first
        merged = merge(merged, Notebook(merged.page_list, {FIRST: second}))
        loser = second if stroke_ids(merged.pages[FIRST]) == [LEFT["id"]] else first
        (self.package / "notebook.json").write_text(document_text(merged.page_list))
        self.page_file(SECOND).unlink()
        self.page_file(FIRST).write_bytes(pack(loser))
        self.file(f"{FIRST} 2.json.gz").write_bytes(pack(merged.pages[FIRST]))
        save(self.package, open_notebook(self.package))
        self.assertEqual(all_stroke_ids(open_notebook(self.package)), {LEFT["id"], OVERLAPPING["id"]})

    def test_a_page_that_only_another_page_list_names_is_found(self):
        opened = open_notebook(self.package)
        page_list = {**opened.page_list, **OTHER_DEVICE, "pages": [FIRST, SECOND, THIRD]}
        (self.package / "notebook 2.json").write_text(document_text(page_list))
        self.file(f"{THIRD} 2.json.gz").write_bytes(pack(page(LEFT, page_id=THIRD)))
        self.assertIn(THIRD, open_notebook(self.package).pages)

    def test_a_file_that_changes_while_it_is_read_is_not_overwritten(self):
        path = self.page_file(FIRST)

        def parse_and_replace(*arguments):
            document = parse(*arguments)
            if document["id"] == FIRST:
                path.write_bytes(pack(page(RIGHT, **OTHER_DEVICE)))
            return document

        with mock.patch("notetrove.store.parse", parse_and_replace):
            opened = open_notebook(self.package)
        write(opened, FIRST, "a", LEFT)
        with self.assertRaises(ChangedError):
            save(self.package, opened, [FIRST])

    def test_plain_and_compressed_files(self):
        opened = open_notebook(self.package)
        write(opened, FIRST, "a", LEFT)
        plain = copy.deepcopy(opened)
        plain.page_list["pageFiles"] = "plain"
        save(self.package, plain, [FIRST, SECOND])
        self.assertTrue(self.file(f"{FIRST}.json").exists())
        again = open_notebook(self.package)
        self.assertEqual(all_stroke_ids(again), {LEFT["id"]})

    def test_saving_a_page_does_not_touch_the_page_list(self):
        before = (self.package / "notebook.json").stat().st_mtime_ns
        opened = open_notebook(self.package)
        write(opened, FIRST, "a", LEFT)
        save(self.package, opened, [FIRST])
        self.assertEqual((self.package / "notebook.json").stat().st_mtime_ns, before)
