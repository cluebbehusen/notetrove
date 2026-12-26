import copy
import itertools
import random
import unittest
from unittest import mock

from notetrove import merging
from notetrove.clocks import advance, compare
from notetrove.merging import add_versions, digest, merge
from notetrove.store import delete_page, edit_page

from .builders import (
    FIRST,
    SECOND,
    THIRD,
    all_stroke_ids,
    change_page_list,
    device_id,
    exchange,
    notebook,
    page,
    stroke,
    stroke_ids,
    strokes,
    with_strokes,
    write,
)

DELETED_AT = "2026-12-26T12:00:00Z"
LEFT = stroke("0000000a", 100, 100)
RIGHT = stroke("0000000b", 300, 100)
OVERLAPPING = stroke("0000000c", 105, 105)


def contents(notebook):
    return notebook.pages, notebook.page_list


def copy_of_losing_page(clock):
    """The copy that is kept when a page with this clock loses a conflict."""
    old = page(LEFT, clock=clock)
    candidates = (page(stroke(f"{n:08x}", 105, 105), clock={"eeeeeeee": 1}) for n in range(99))
    winner = next(p for p in candidates if digest(p, "id") > digest(old, "id"))
    pages = {}
    add_versions(pages, [old, winner], [])
    return next(p for p in pages.values() if p["id"] != FIRST)


def edit_to_copy_survives():
    """Edits a copy, and then receives the same copy made from a version with higher counters."""
    copied = copy_of_losing_page({"aaaaaaaa": 5})
    edited = notebook(FIRST)
    edited.pages[copied["id"]] = copied
    write(edited, copied["id"], "b", RIGHT)
    add_versions(edited.pages, [copy_of_losing_page({"aaaaaaaa": 5, "bbbbbbbb": 2})], [])
    return RIGHT["id"] in all_stroke_ids(edited)


def results_of_newer_rules_settle():
    """Three devices have settled the same conflict into different page lists, by rules newer than these."""
    devices = [notebook(FIRST) for _ in range(3)]
    for side, tags in zip(devices, ("cba", "bca", "acb"), strict=True):
        side.page_list.update(clock={"aaaaaaaa": 1}, tags=list(tags), merged=merging.RULES + 1)
    for _ in range(6):
        before = copy.deepcopy(devices)
        for index in range(3):
            for step in (1, 2):
                devices[index] = merge(devices[index], copy.deepcopy(before[(index + step) % 3]))
    return all(contents(side) == contents(devices[0]) for side in devices)


class ClockTests(unittest.TestCase):
    def test_comparing(self):
        for a, b, expected in (
            ({}, {}, "same"),
            ({"a": 1}, {}, "newer"),
            ({"a": 1}, {"a": 1, "b": 1}, "older"),
            ({"a": 1}, {"b": 1}, "conflict"),
        ):
            self.assertEqual(compare(a, b), expected)

    def test_a_counter_is_never_used_twice(self):
        self.assertEqual(advance({"a": 1}, "a", {"a": 5}), {"a": 6})


class ConflictTests(unittest.TestCase):
    def merged_both_ways(self, a, b):
        forward, backward = merge(a, copy.deepcopy(b)), merge(b, copy.deepcopy(a))
        self.assertEqual(contents(forward), contents(backward))
        return forward

    def test_writing_in_different_places_is_combined(self):
        a, b = notebook(FIRST), notebook(FIRST)
        write(a, FIRST, "a", LEFT)
        write(b, FIRST, "b", RIGHT)
        merged = self.merged_both_ways(a, b)
        self.assertEqual(list(merged.pages), [FIRST])
        self.assertEqual(all_stroke_ids(merged), {LEFT["id"], RIGHT["id"]})
        self.assertEqual(merged.notes, [("combined", FIRST)])

    def test_overlapping_writing_keeps_both_pages(self):
        a, b = notebook(FIRST, SECOND), notebook(FIRST, SECOND)
        write(a, FIRST, "a", LEFT)
        write(b, FIRST, "b", OVERLAPPING)
        merged = self.merged_both_ways(a, b)
        copies = [p for p in merged.pages.values() if p.get("conflictOf") == FIRST]
        self.assertEqual(len(copies), 1)
        self.assertEqual(merged.page_list["pages"], [FIRST, copies[0]["id"], SECOND])
        self.assertEqual(all_stroke_ids(merged), {LEFT["id"], OVERLAPPING["id"]})

    def test_an_edit_wins_over_a_deletion(self):
        a, b = notebook(FIRST, SECOND), notebook(FIRST, SECOND)
        delete_page(a, FIRST, device_id("a"), DELETED_AT)
        write(b, FIRST, "b", LEFT)
        self.assertIn(FIRST, self.merged_both_ways(a, b).pages)

    def test_two_deletions_stay_deleted(self):
        a, b = notebook(FIRST, SECOND), notebook(FIRST, SECOND)
        write(a, FIRST, "a", LEFT)
        old = copy.deepcopy(a)
        delete_page(a, FIRST, device_id("a"), DELETED_AT)
        delete_page(b, FIRST, device_id("b"), DELETED_AT)
        self.assertNotIn(FIRST, merge(merge(a, b), old).pages)
        self.assertNotIn(FIRST, merge(old, merge(b, a)).pages)

    def test_the_newer_page_list_wins(self):
        a, b = notebook(FIRST, SECOND), notebook(FIRST, SECOND)
        bookmark = {"page": SECOND, "title": "Start"}
        change_page_list(b, "b", pages=[SECOND, FIRST], bookmarks=[bookmark])
        merged = self.merged_both_ways(a, b)
        self.assertEqual(merged.page_list["pages"], [SECOND, FIRST])
        self.assertEqual(merged.page_list["bookmarks"], [bookmark])

    def test_tags_of_both_sides_are_kept(self):
        a, b = notebook(FIRST), notebook(FIRST)
        change_page_list(a, "a", tags=["exam", "math"])
        change_page_list(b, "b", tags=["exam", "summer"])
        tags = self.merged_both_ways(a, b).page_list["tags"]
        self.assertEqual(sorted(tags), ["exam", "math", "summer"])

    def test_a_missing_page_stays_listed(self):
        a, b = notebook(FIRST, SECOND), notebook(FIRST, SECOND)
        del a.pages[FIRST], b.pages[FIRST]
        merged = self.merged_both_ways(a, b)
        self.assertEqual(merged.page_list["pages"], [FIRST, SECOND])
        self.assertEqual(merged.notes, [("missing", FIRST)])

    def test_a_missing_page_that_was_deleted_is_not_listed(self):
        a, b = notebook(FIRST, SECOND), notebook(FIRST, SECOND)
        delete_page(a, FIRST, device_id("a"), DELETED_AT)
        del b.pages[FIRST]
        self.assertEqual(self.merged_both_ways(a, b).page_list["pages"], [SECOND])

    def test_an_old_version_does_not_outrank_an_edited_copy(self):
        self.assertTrue(edit_to_copy_survives())

    def test_the_origin_of_a_copy_follows_the_newer_version(self):
        a, b = notebook(FIRST, SECOND), notebook(FIRST, SECOND)
        a.pages[SECOND] = page(LEFT, page_id=SECOND, conflictOf=FIRST, clock={"aaaaaaaa": 1})
        for clock, expected in (({"aaaaaaaa": 2}, None), ({"bbbbbbbb": 1}, FIRST)):
            b.pages[SECOND] = page(LEFT, page_id=SECOND, clock=clock)
            self.assertEqual(self.merged_both_ways(a, b).pages[SECOND].get("conflictOf"), expected)

    def test_unknown_fields_of_deletion_marks_are_kept(self):
        a, b = notebook(FIRST), notebook(FIRST)
        for side, letter, fields in (
            (a, "a", {"reason": "old", "x": 1}),
            (b, "b", {"reason": "new", "y": 2}),
        ):
            delete_page(side, FIRST, device_id(letter), DELETED_AT)
            side.page_list["deletedPages"][FIRST].update(fields)
        mark = self.merged_both_ways(a, b).page_list["deletedPages"][FIRST]
        self.assertEqual(
            {name: mark[name] for name in ("reason", "x", "y")}, {"reason": "old", "x": 1, "y": 2}
        )

    def test_merging_a_notebook_with_itself_changes_nothing(self):
        a = notebook(FIRST, SECOND)
        del a.page_list["deletedPages"]
        a.page_list["bookmarks"] = [{"page": FIRST, "title": "Start"}]
        self.assertEqual(contents(self.merged_both_ways(a, a)), contents(a))

    def test_a_list_made_by_newer_rules_wins(self):
        a, b = notebook(FIRST), notebook(FIRST)
        a.page_list.update(clock={"aaaaaaaa": 1}, tags=["a"], merged=9)
        b.page_list.update(clock={"aaaaaaaa": 1}, tags=["b"])
        self.assertEqual(self.merged_both_ways(a, b).page_list, a.page_list)

    def test_a_missing_copy_is_made_again(self):
        a, b = notebook(FIRST), notebook(FIRST)
        write(a, FIRST, "a", LEFT)
        write(b, FIRST, "b", OVERLAPPING)
        merged = merge(a, copy.deepcopy(b))
        [copied] = [page_id for page_id in merged.pages if page_id != FIRST]
        late = copy.deepcopy(merged)
        del late.pages[copied]
        loser = a if all_stroke_ids(late) == all_stroke_ids(b) else b
        restored = self.merged_both_ways(late, loser)
        self.assertEqual(restored.pages, merged.pages)
        self.assertEqual(restored.page_list["pages"], merged.page_list["pages"])
        self.assertEqual(restored.notes, [("made again", copied)])

    def test_a_deleted_copy_is_not_made_again(self):
        a, b = notebook(FIRST), notebook(FIRST)
        write(a, FIRST, "a", LEFT)
        write(b, FIRST, "b", OVERLAPPING)
        merged = merge(a, copy.deepcopy(b))
        [copied] = [page_id for page_id in merged.pages if page_id != FIRST]
        delete_page(merged, copied, device_id("c"), DELETED_AT)
        merged.page_list["pages"].append(copied)
        for side, letter in ((a, "a"), (b, "b")):
            side.pages[FIRST] = {**side.pages[FIRST], "clock": {device_id(letter): 3}}
            merged.pages[FIRST]["clock"][device_id(letter)] = 3
            self.assertNotIn(copied, self.merged_both_ways(merged, side).pages)

    def test_a_recovered_page_stays_listed_before_its_new_version_arrives(self):
        a, b = notebook(FIRST, SECOND), notebook(FIRST, SECOND)
        old = copy.deepcopy(a)
        delete_page(a, FIRST, device_id("a"), DELETED_AT)
        write(b, FIRST, "b", LEFT)
        recovered = merge(a, copy.deepcopy(b))
        recovered.pages[FIRST] = old.pages[FIRST]
        self.assertEqual(self.merged_both_ways(recovered, a).page_list["pages"], [FIRST, SECOND])
        del recovered.pages[FIRST]
        merged = self.merged_both_ways(recovered, a)
        self.assertEqual(merged.page_list["pages"], [FIRST, SECOND])
        self.assertEqual(merged.notes, [("missing", FIRST)])

        recovered.pages[FIRST] = b.pages[FIRST]
        delete_page(recovered, FIRST, device_id("a"), DELETED_AT)
        self.assertEqual(self.merged_both_ways(recovered, b).page_list["pages"], [SECOND])

    def test_a_page_made_by_newer_rules_is_kept_as_it_is(self):
        a, b = notebook(FIRST), notebook(FIRST)
        a.pages[FIRST] = page(LEFT, clock={"aaaaaaaa": 1}, merged=1)
        b.pages[FIRST] = page(OVERLAPPING, clock={"aaaaaaaa": 1}, merged=2)
        self.assertEqual(self.merged_both_ways(a, b).pages, b.pages)

    def test_results_of_newer_rules_are_not_exchanged_forever(self):
        self.assertTrue(results_of_newer_rules_settle())

    def test_different_notebooks_are_never_merged(self):
        other = notebook(FIRST)
        other.page_list["id"] = "cccccccc-0000-4000-8000-000000000002"
        with self.assertRaises(ValueError):
            merge(notebook(FIRST), other)


class RandomHistory:
    """Devices that write, erase, add, delete, and move pages, and merge at random moments."""

    def __init__(self, seed, rules):
        self.random = random.Random(seed)
        self.rules = rules
        self.devices = {letter: notebook(FIRST, SECOND, THIRD) for letter in rules}
        self.numbers = itertools.count(1)
        self.written, self.discarded = set(), set()
        for _ in range(self.random.randint(5, 30)):
            self.act()

    def act(self):
        action = self.random.choice([self.write] * 5 + [self.merge] * 2 + self.rare_actions())
        action(self.random.choice(list(self.devices)))

    def rare_actions(self):
        return [self.erase, self.add, self.delete, self.move, self.exchange, self.resize, self.tag]

    def any_page(self, letter):
        return self.random.choice(sorted(self.devices[letter].pages) or [None])

    def write(self, letter):
        if (page_id := self.any_page(letter)) is None:
            return
        x, y = self.random.randrange(12) * 40, self.random.randrange(16) * 40
        new = stroke(f"{next(self.numbers):08x}", x, y)
        write(self.devices[letter], page_id, letter, new)
        self.written.add(new["id"])

    def erase(self, letter):
        notebook, page_id = self.devices[letter], self.any_page(letter)
        if page_id is None or not strokes(notebook.pages[page_id]):
            return
        old = notebook.pages[page_id]
        gone = self.random.choice(stroke_ids(old))
        kept = [s for s in strokes(old) if s["id"] != gone]
        erased = sorted({*old.get("erased", []), gone})
        mark = notebook.page_list["deletedPages"].get(page_id, {"clock": {}})
        clock = advance(old["clock"], device_id(letter), mark["clock"])
        notebook.pages[page_id] = with_strokes(old, kept, erased=erased, clock=clock)
        self.discarded.add(gone)

    def resize(self, letter):
        """A change that can't be combined with anything."""
        if (page_id := self.any_page(letter)) is None:
            return
        size = [self.random.randint(500, 700), 800]
        edit_page(self.devices[letter], page_id, device_id(letter), size=size)

    def tag(self, letter):
        tags = [*self.devices[letter].page_list.get("tags", []), self.random.choice("xyz")]
        change_page_list(self.devices[letter], letter, tags=tags)

    def add(self, letter):
        notebook = self.devices[letter]
        page_id = f"bbbbbbbb-0000-4000-8000-{next(self.numbers):012x}"
        notebook.pages[page_id] = page(page_id=page_id, clock={device_id(letter): 1})
        change_page_list(notebook, letter, pages=[page_id, *notebook.page_list["pages"]])

    def delete(self, letter):
        if (page_id := self.any_page(letter)) is not None:
            self.discarded.update(stroke_ids(self.devices[letter].pages[page_id]))
            delete_page(self.devices[letter], page_id, device_id(letter), DELETED_AT)

    def move(self, letter):
        if (page_id := self.any_page(letter)) is not None:
            notebook = self.devices[letter]
            order = [i for i in notebook.page_list["pages"] if i != page_id]
            order.insert(self.random.randint(0, len(order)), page_id)
            change_page_list(notebook, letter, pages=order)

    def merge(self, letter):
        other = self.random.choice([name for name in self.devices if name != letter])
        theirs = copy.deepcopy(self.devices[other])
        self.devices[letter] = merge(self.devices[letter], theirs, self.rules[letter])

    def exchange(self, _):
        exchange(self.devices, self.rules)

    def settle(self):
        """Exchanges versions until nothing changes. Returns whether all devices agree."""
        for _ in range(12):
            before = copy.deepcopy([contents(d) for d in self.devices.values()])
            exchange(self.devices, self.rules)
            if [contents(d) for d in self.devices.values()] == before:
                return all(state == before[0] for state in before)
        return False


class HistoryTests(unittest.TestCase):
    seeds = range(300)

    def test_nothing_is_lost_and_all_devices_agree(self):
        for seed in self.seeds:
            letters = "abcd"[: 2 + seed % 3]
            history = RandomHistory(seed, dict.fromkeys(letters, merging.RULES))
            with self.subTest(seed=seed):
                self.assertTrue(history.settle())
                merged = history.devices["a"]
                self.assertEqual(history.written - history.discarded - all_stroke_ids(merged), set())
                self.assertEqual(sorted(merged.page_list["pages"]), sorted(merged.pages))
                for merged_page in merged.pages.values():
                    ids = stroke_ids(merged_page)
                    self.assertEqual(len(ids), len(set(ids)))
                    self.assertTrue(set(ids).isdisjoint(merged_page.get("erased", [])))

    def test_the_order_of_merging_makes_no_difference(self):
        for seed in self.seeds:
            devices = RandomHistory(seed, {"a": 1, "b": 1}).devices
            forward = merge(devices["a"], copy.deepcopy(devices["b"]))
            backward = merge(devices["b"], copy.deepcopy(devices["a"]))
            self.assertEqual(contents(forward), contents(backward), seed)

    def test_devices_with_older_rules_agree_too(self):
        for seed in self.seeds:
            history = RandomHistory(seed, {"a": 0, "b": 1, "c": seed % 2})
            with self.subTest(seed=seed):
                self.assertTrue(history.settle())
                remaining = all_stroke_ids(history.devices["a"])
                self.assertEqual(history.written - history.discarded - remaining, set())


class BrokenRuleTests(unittest.TestCase):
    """The tests above have to notice each of these mistakes."""

    def assert_noticed(self, name, replacement, rules):
        with mock.patch.object(merging, name, replacement):
            for seed in range(400):
                history = RandomHistory(seed, rules)
                agree = history.settle()
                remaining = all_stroke_ids(history.devices["a"])
                if not agree or history.written - history.discarded - remaining:
                    return
        self.fail(f"no history noticed the broken {name}")

    def test_dropping_strokes_when_combining(self):
        combine = merging.combine

        def broken(first, second):
            return first if combine(first, second) else None

        self.assert_noticed("combine", broken, {"a": 1, "b": 1})

    def test_marking_results_with_a_lower_number(self):
        with mock.patch.object(merging, "rules_for", lambda a, b, rules: (rules, rules)):
            self.assertFalse(results_of_newer_rules_settle())

    def test_keeping_the_counters_of_the_original_in_a_copy(self):
        with mock.patch.object(merging, "clock_of_copy", lambda clock, copy_id: clock):
            self.assertFalse(edit_to_copy_survives())
