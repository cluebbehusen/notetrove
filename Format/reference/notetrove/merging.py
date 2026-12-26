"""Merging two versions of a notebook. See section 10 of the specification."""

import hashlib
import uuid
from dataclasses import dataclass, field

from .clocks import compare, join
from .combining import are_same, combine, weave, without
from .documents import canonical_json, is_integer, is_uuid

RULES = 1
RULES_FOR_EQUAL_CLOCKS = 1


@dataclass
class Notebook:
    """A page list and the pages that could be read, by id. `notes` are things a person should be told."""

    page_list: dict
    pages: dict
    notes: list = field(default_factory=list)


def digest(document, *ignored):
    """The SHA-256 of a document's contents, without the fields that only say which version it is."""
    contents = without(document, "clock", "merged", *ignored)
    return hashlib.sha256(canonical_json(contents).encode()).hexdigest()


def clock_of_copy(clock, copy_id):
    """Renames the counters, so that old versions of the original can't outrank an edit made to the copy."""
    renamed = {}
    for device, count in clock.items():
        name = hashlib.sha256(f"{copy_id}/{device}".encode()).hexdigest()[:8]
        renamed[name] = max(count, renamed.get(name, 0))
    return renamed


def conflict_copy(page):
    """The page that is added when this version loses a conflict. Every device makes the same one."""
    copy_id = str(uuid.uuid5(uuid.UUID(page["id"]), digest(page, "id", "conflictOf")))
    return {**page, "id": copy_id, "conflictOf": page["id"], "clock": clock_of_copy(page["clock"], copy_id)}


def rules_of(document):
    """The version of the merge rules that last settled a conflict in a document."""
    return document["merged"] if is_integer(document.get("merged")) else 0


def rules_for(a, b, rules):
    """The version of the rules that settles a conflict, and the number to store in `merged`.

    With equal clocks no version can be told from the result it was settled into. Devices would go on
    exchanging them if they didn't all follow the same rules and keep the higher number.
    """
    if compare(a["clock"], b["clock"]) == "same":
        return RULES_FOR_EQUAL_CLOCKS, max(RULES_FOR_EQUAL_CLOCKS, rules_of(a))
    return rules, rules


def original_of(page):
    return page["conflictOf"] if is_uuid(page.get("conflictOf")) else ""


def with_version(document, clock, rules):
    marked = {**without(document, "merged"), "clock": clock}
    return {**marked, "merged": rules} if rules else marked


def newer_of(a, b):
    """The version to keep, or None if the two conflict.

    Two documents with the same edits can differ if other versions of these rules have settled a
    conflict in them. The result of the newer rules is kept.
    """
    order = compare(a["clock"], b["clock"])
    if order in ("newer", "older"):
        return a if order == "newer" else b
    if order == "same" and rules_of(a) != rules_of(b):
        return a if rules_of(a) > rules_of(b) else b
    return None


def join_same_contents(a, b):
    """Joins the clocks of two versions that differ at most in `conflictOf`."""
    order = compare(a["clock"], b["clock"])
    if order == "older" or (order != "newer" and original_of(a) < original_of(b)):
        a, b = b, a
    return with_version(a, join(a["clock"], b["clock"]), max(rules_of(a), rules_of(b)))


def add_version(pages, page, notes, rules=RULES):
    """Adds a version of a page to `pages`. Returns a copy to add as well if both versions have to stay."""
    page_id = page["id"]
    other = pages.setdefault(page_id, page)
    if other is page:
        return None
    ours, theirs = digest(page, "id", "conflictOf"), digest(other, "id", "conflictOf")
    if ours == theirs:
        pages[page_id] = join_same_contents(page, other)
        return None
    if newer := newer_of(page, other):
        pages[page_id] = newer
        return None

    winner, loser = (page, other) if ours > theirs else (other, page)
    clock = join(page["clock"], other["clock"])
    rules, mark = rules_for(page, other, rules)
    if rules >= 1 and (combined := combine(winner, loser)):
        pages[page_id] = with_version(combined, clock, mark)
        notes.append(("combined", page_id))
        return None
    pages[page_id] = with_version(winner, clock, mark)
    copy = conflict_copy(loser)
    notes.append(("kept both", page_id, copy["id"]))
    return copy


def add_versions(pages, versions, notes, rules=RULES):
    """Adds versions of pages, and then the copies that this makes.

    A copy can already exist in several versions. Those have to be settled first, or the result would
    depend on the order.
    """
    while versions:
        copies = [add_version(pages, page, notes, rules) for page in versions]
        versions = sorted(filter(None, copies), key=lambda copy: copy["id"])


def join_values(name, one, two):
    if name == "clock":
        return join(one, two)
    return max(one, two, key=lambda value: canonical_json(value).encode())


def join_marks(a, b):
    """Joins two deletion marks field by field."""
    shared = {name: join_values(name, a[name], b[name]) for name in a if name in b}
    return {**a, **b, **shared}


def merge_deletions(a, b):
    ours, theirs = a.get("deletedPages", {}), b.get("deletedPages", {})
    shared = {page_id: join_marks(ours[page_id], theirs[page_id]) for page_id in ours if page_id in theirs}
    return dict(sorted({**ours, **theirs, **shared}.items()))


def was_recovered(page_id, page_lists, deletions):
    """Whether a page is listed together with its latest deletion mark.

    Then someone has brought it back since, even if the newer version of it hasn't arrived.
    """
    latest = deletions[page_id]["clock"]
    marks = [p.get("deletedPages", {}).get(page_id) for p in page_lists if page_id in p["pages"]]
    return any(mark is not None and compare(mark["clock"], latest) == "same" for mark in marks)


def is_deleted(page, page_lists, deletions):
    if page["id"] not in deletions or was_recovered(page["id"], page_lists, deletions):
        return False
    return compare(page["clock"], deletions[page["id"]]["clock"]) in ("same", "older")


def insert_after_original(order, page):
    original = original_of(page)
    position = order.index(original) + 1 if original in order else len(order)
    order.insert(position, page["id"])


def merge_order(first, second, pages, missing):
    existing = {*pages, *missing}
    order = weave(*([i for i in page_list["pages"] if i in existing] for page_list in (first, second)))
    unlisted = [page for page_id, page in pages.items() if page_id not in order]
    for page in sorted(unlisted, key=lambda p: (original_of(p), p["id"])):
        insert_after_original(order, page)
    return order


def entries_of(page_list, name):
    return page_list[name] if isinstance(page_list.get(name), list) else []


def without_dead_bookmarks(page_list):
    bookmarks = entries_of(page_list, "bookmarks")
    kept = [mark for mark in bookmarks if isinstance(mark, dict) and mark.get("page") in page_list["pages"]]
    return page_list if len(kept) == len(bookmarks) else {**page_list, "bookmarks": kept}


def merge_page_lists(a, b, pages, missing, deletions, rules):
    ours, theirs = digest(a, "id"), digest(b, "id")
    newer = newer_of(a, b)
    if newer is b or (newer is None and theirs > ours):
        a, b = b, a

    clock = join(a["clock"], b["clock"])
    if ours == theirs:
        merged = with_version(a, clock, max(rules_of(a), rules_of(b)))
    else:
        merged = with_version(a, clock, rules_of(a) if newer else rules_for(a, b, rules)[1])
    merged["pages"] = merge_order(a, b, pages, missing)
    if deletions:
        merged["deletedPages"] = deletions
    if newer is None:
        for name in ("bookmarks", "tags"):
            entries = entries_of(a, name)
            if added := [
                new for new in entries_of(b, name) if not any(are_same(new, old) for old in entries)
            ]:
                merged[name] = entries + added
    return without_dead_bookmarks(merged)


def missing_pages(page_lists, pages, deletions):
    """Listed pages that neither side has, and that nobody has deleted."""
    listed = weave(*(page_list["pages"] for page_list in page_lists))
    absent = [page_id for page_id in listed if page_id not in pages]
    return [i for i in absent if i not in deletions or was_recovered(i, page_lists, deletions)]


def restore_copies(pages, versions, missing, deletions, notes):
    """Makes missing conflict copies again if the version that lost is at hand. Returns what is still missing.

    A sync service can deliver the winning page and the page list long before the copy. Until then
    the writing in the copy would be nowhere to be seen.
    """
    if missing:
        for copy in map(conflict_copy, versions):
            if copy["id"] in missing and copy["id"] not in deletions:
                add_version(pages, copy, notes)
    restored = [page_id for page_id in missing if page_id in pages]
    notes += [("made again", page_id) for page_id in restored]
    return [page_id for page_id in missing if page_id not in pages]


def merge(a, b, rules=RULES):
    """Merges two versions of the same notebook. The order of the two makes no difference.

    Assets are files, so the caller has to copy those that only one side has.
    """
    if a.page_list["id"] != b.page_list["id"]:
        raise ValueError("these are different notebooks")
    notes, pages = [], dict(a.pages)
    versions = [*a.pages.values(), *b.pages.values()]
    add_versions(pages, [page for _, page in sorted(b.pages.items())], notes, rules)

    page_lists = a.page_list, b.page_list
    deletions = merge_deletions(*page_lists)
    for page_id in [i for i, page in pages.items() if is_deleted(page, page_lists, deletions)]:
        del pages[page_id]
    one_sided = [i for i in sorted(pages) if i in deletions and (i not in a.pages or i not in b.pages)]
    notes += [("edited after it was deleted", page_id) for page_id in one_sided]

    absent = missing_pages(page_lists, pages, deletions)
    missing = restore_copies(pages, versions, absent, deletions, notes)
    page_list = merge_page_lists(*page_lists, pages, missing, deletions, rules)
    notes += [("missing", page_id) for page_id in page_list["pages"] if page_id in missing]
    return Notebook(page_list, pages, notes)
