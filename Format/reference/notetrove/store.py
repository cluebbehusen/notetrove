"""Opening and saving notebooks. See section 10 of the specification.

This shows the required order of steps and is used in tests. An app also has to lock files against
other programs, which depends on the operating system.
"""

import hashlib
import os
import re
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path

from .clocks import advance, join
from .documents import UUID, FormatError, NewerVersionError, load, pack, page_files, parse, read
from .merging import Notebook, add_versions, insert_after_original, is_deleted, merge, restore_copies
from .validation import Report, check_page

TEMPORARY_PAGE_LIST = re.compile(r"\.notebook\.json\.[0-9a-f]{8}\.tmp")
TEMPORARY_PAGE = re.compile(rf"\.{UUID.pattern}\.json(\.gz)?\.[0-9a-f]{{8}}\.tmp")
TEMPORARY_FILE_LIFETIME = 3600


class ChangedError(Exception):
    """A file is no longer the one that was read. Open the notebook again, merge, and save."""


@dataclass
class OpenNotebook(Notebook):
    """A notebook together with what is known about its files.

    `fingerprints` holds the SHA-256 of every file as it was read. `absorbed` lists files whose contents
    have become part of other pages, so that they can be removed after the next save. `unsaved` pages
    differ from their file. `locked` pages are partly damaged and must not be written.
    """

    fingerprints: dict = field(default_factory=dict)
    absorbed: list = field(default_factory=list)
    unsaved: set = field(default_factory=set)
    locked: set = field(default_factory=set)
    is_read_only: bool = False


def fingerprint(path):
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None


def is_compressed(notebook):
    return notebook.page_list.get("pageFiles", "gzip") == "gzip"


def page_name(notebook, page_id):
    return f"pages/{page_id}.json" + (".gz" if is_compressed(notebook) else "")


def interrupted_saves(paths, kind):
    """Complete temporary files that are too old to belong to a save in progress. Removes incomplete ones.

    A complete file can be the only copy of a version, so it is merged like any other version.
    """
    complete = []
    for path in sorted(paths):
        if time.time() - path.stat().st_mtime < TEMPORARY_FILE_LIFETIME:
            continue
        try:
            load(path, kind)
        except NewerVersionError:
            continue
        except FormatError:
            path.unlink()
        else:
            complete.append(path)
    return complete


def leftovers(folder, name, kind):
    return interrupted_saves([path for path in folder.glob(".*") if name.fullmatch(path.name)], kind)


def read_document(notebook, path, name, kind):
    """Reads a file and remembers its fingerprint. Both come from the same bytes, as the file can change."""
    data = read(path)
    document = parse(data, path.name, kind)
    notebook.fingerprints[name] = hashlib.sha256(data).hexdigest()
    return document


def read_page_lists(notebook, package, page_ids):
    """Reads `notebook.json` and returns other versions of it.

    If it is damaged, the pages are listed in a made-up order, read-only.
    """
    try:
        notebook.page_list = read_document(notebook, package / "notebook.json", "notebook.json", "notetrove")
    except NewerVersionError:
        raise
    except (FormatError, OSError) as error:
        notebook.notes.append(("page list lost", str(error)))
        notebook.is_read_only = True
        notebook.page_list = {
            "format": "notetrove",
            "version": "0.1",
            "id": str(uuid.uuid4()),
            "clock": {},
            "pages": sorted(page_ids),
        }
        return []

    others = []
    paths = [path for path in sorted(package.glob("notebook*.json")) if path.name != "notebook.json"]
    for path in paths + leftovers(package, TEMPORARY_PAGE_LIST, "notetrove"):
        try:
            other = read_document(notebook, path, path.name, "notetrove")
        except (FormatError, OSError) as error:
            notebook.notes.append(("unreadable", path.name, str(error)))
            continue
        if other["id"] == notebook.page_list["id"]:
            others.append(other)
            notebook.absorbed.append(path.name)
    return others


def read_page(notebook, path, expected_id, known_ids):
    """Returns the page in one file, or None if the file can't be used."""
    name = f"pages/{path.name}"
    try:
        page = read_document(notebook, path, name, "notetrove-page")
        if expected_id is not None and page["id"] != expected_id:
            raise FormatError("its id does not match its name")
        if page["id"] not in known_ids and not TEMPORARY_PAGE.fullmatch(path.name):
            raise FormatError("belongs to no page")
    except (FormatError, OSError) as error:
        notebook.fingerprints.pop(name, None)
        notebook.notes.append(("unreadable", name, str(error)))
        return None

    report = Report()
    check_page(page, name, report)
    if report.errors:
        notebook.locked.add(page["id"])
        notebook.notes.append(("partly damaged", page["id"], report.errors[0]))
    return page


def read_pages(notebook, package, known_ids):
    """Reads all page files. Returns every version, the pages as they are on disk, and unreadable ids."""
    named, others = page_files(package)
    others += leftovers(package / "pages", TEMPORARY_PAGE, "notetrove-page")
    files = [(path, page_id) for page_id, paths in named.items() for path in paths]
    versions, on_disk, unreadable = [], {}, set()
    for path, page_id in files + [(path, None) for path in others]:
        name = f"pages/{path.name}"
        page = read_page(notebook, path, page_id, known_ids | named.keys())
        if page is None:
            unreadable.add(page_id)
            continue
        versions.append(page)
        if name == page_name(notebook, page_id):
            on_disk[page_id] = page
        elif page_id is None or len(named[page_id]) > 1:
            notebook.absorbed.append(name)
    return versions, on_disk, unreadable


def drop_deleted_pages(notebook):
    """Drops pages whose deletion was interrupted, and versions that arrived after it."""
    deletions = notebook.page_list.get("deletedPages", {})
    for page_id, page in list(notebook.pages.items()):
        if is_deleted(page, [notebook.page_list], deletions):
            del notebook.pages[page_id]


def list_recovered_pages(notebook):
    order = list(notebook.page_list["pages"])
    for page_id, page in notebook.pages.items():
        if page_id not in order:
            insert_after_original(order, page)
            notebook.notes.append(("recovered", page_id))
    notebook.page_list = {**notebook.page_list, "pages": order}


def open_notebook(package):
    """Reads a notebook. Missing and unreadable pages are noted, and never replaced by blank ones."""
    package = Path(package)
    notebook = OpenNotebook({}, {})
    other_lists = read_page_lists(notebook, package, page_files(package)[0])
    known_ids = {i for page_list in (notebook.page_list, *other_lists) for i in page_list["pages"]}
    versions, on_disk, unreadable = read_pages(notebook, package, known_ids)

    add_versions(notebook.pages, versions, notebook.notes)
    for other in other_lists:
        merged = merge(Notebook(notebook.page_list, notebook.pages), Notebook(other, notebook.pages))
        notebook.page_list = merged.page_list
    drop_deleted_pages(notebook)

    missing = [i for i in notebook.page_list["pages"] if i not in notebook.pages and i not in unreadable]
    deletions = notebook.page_list.get("deletedPages", {})
    missing = restore_copies(notebook.pages, versions, missing, deletions, notebook.notes)
    list_recovered_pages(notebook)
    notebook.notes += [("missing", page_id) for page_id in missing]
    notebook.unsaved = {i for i, page in notebook.pages.items() if page != on_disk.get(i)}
    return notebook


def replace(package, name, data, fingerprints, at_step):
    """Replaces a file so that readers see the old or the new contents, and nothing newer is lost."""
    path = package / name
    new = hashlib.sha256(data).hexdigest()
    if new == fingerprints.get(name):
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.parent / f".{path.name}.{uuid.uuid4().hex[:8]}.tmp"
    with open(temporary, "wb") as file:
        half = len(data) // 2
        file.write(data[:half])
        file.flush()
        at_step(f"half of {name}")
        file.write(data[half:])
        file.flush()
        os.fsync(file.fileno())
    at_step(f"before replacing {name}")
    # A version can still arrive between this check and the replacement. Python can't exchange two
    # files atomically, which the specification recommends for closing that gap.
    if fingerprint(path) != fingerprints.get(name):
        temporary.unlink()
        raise ChangedError(name)
    os.replace(temporary, path)
    fingerprints[name] = new
    at_step(f"after replacing {name}")


def files_to_remove(package, notebook, removed):
    kept = {page_name(notebook, page_id) for page_id in notebook.pages}
    absorbed = [name for name in notebook.absorbed if name not in kept]
    others = {n: f for n, f in notebook.fingerprints.items() if n not in absorbed}
    if any(fingerprint(package / name) != known for name, known in others.items()):
        absorbed = []
    pages = [f"pages/{page_id}.json{suffix}" for page_id in removed for suffix in ("", ".gz")]
    return absorbed + [name for name in pages if name in notebook.fingerprints]


def save(package, notebook, changed=(), removed=(), at_step=lambda name: None):
    """Writes `changed` pages, the page list, and deletions. Unsaved pages are always included.

    New pages are written first, so that nothing refers to a page that isn't on disk yet. Existing pages
    keep the given order: when strokes move between pages, name the destination before the source.
    `at_step` is called between steps, which lets tests interrupt a save.
    """
    package = Path(package)
    if notebook.is_read_only:
        raise FormatError("the notebook was opened read-only")
    unsaved = sorted(i for i in notebook.unsaved if i in notebook.pages)
    changed = list(dict.fromkeys([*changed, *unsaved]))
    if locked := notebook.locked.intersection(changed):
        raise FormatError(f"partly damaged pages can't be saved: {sorted(locked)}")

    def is_on_disk(page_id):
        names = f"pages/{page_id}.json", f"pages/{page_id}.json.gz"
        return any(name in notebook.fingerprints for name in names)

    for page_id in sorted(changed, key=is_on_disk):
        data = pack(notebook.pages[page_id], is_compressed(notebook))
        replace(package, page_name(notebook, page_id), data, notebook.fingerprints, at_step)
    notebook.unsaved = set()
    page_list = pack(notebook.page_list, False)
    replace(package, "notebook.json", page_list, notebook.fingerprints, at_step)

    for name in files_to_remove(package, notebook, removed):
        at_step(f"before removing {name}")
        found = fingerprint(package / name)
        if found not in (None, notebook.fingerprints[name]):
            raise ChangedError(name)
        (package / name).unlink(missing_ok=True)


def edit_page(notebook, page_id, device, **changes):
    """Changes fields of a page and gives it a clock above any this device has used for the page."""
    page = notebook.pages[page_id]
    mark = notebook.page_list.get("deletedPages", {}).get(page_id, {"clock": {}})
    clock = advance(page["clock"], device, mark["clock"])
    notebook.pages[page_id] = {**page, **changes, "clock": clock}


def delete_page(notebook, page_id, device, at):
    """Removes a page. The mark keeps its clock, so that only edits nobody has seen can bring it back."""
    marks = notebook.page_list.get("deletedPages", {})
    before = marks.get(page_id, {"clock": {}})["clock"]
    clock = advance(notebook.pages.pop(page_id)["clock"], device, before)
    notebook.page_list = {
        **notebook.page_list,
        "clock": advance(notebook.page_list["clock"], device),
        "pages": [i for i in notebook.page_list["pages"] if i != page_id],
        "deletedPages": {**marks, page_id: {"clock": join(before, clock), "at": at}},
    }
