"""Reading and writing the JSON files of a notebook. See sections 2 and 3 of the specification."""

import gzip
import json
import math
import re
import zlib
from decimal import Decimal
from pathlib import Path

from .clocks import LARGEST_COUNTER

VERSION = "0.1"
LARGEST_FILE = 64 * 1024 * 1024
LARGEST_PAGE = 20_000

UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
DEVICE_ID = re.compile(r"[0-9a-f]{8}")


class FormatError(ValueError):
    """A file can't be used."""


class NewerVersionError(FormatError):
    """A file is intact, but it was written by newer software and must not be changed."""


def is_uuid(value):
    return isinstance(value, str) and UUID.fullmatch(value) is not None


def is_integer(value):
    return isinstance(value, int) and not isinstance(value, bool)


def is_clock(value):
    return isinstance(value, dict) and all(
        DEVICE_ID.fullmatch(device) and is_integer(count) and 0 <= count <= LARGEST_COUNTER
        for device, count in value.items()
    )


def number_text(value):
    """The shortest decimal without an exponent that reads back as the same number."""
    if isinstance(value, int):
        return json.dumps(value)
    if not math.isfinite(value):
        raise FormatError("numbers must be finite")
    return format(Decimal(repr(value)), "f").removesuffix(".0")


def one_line(value):
    if isinstance(value, dict):
        fields = [f"{json.dumps(k, ensure_ascii=False)}:{one_line(v)}" for k, v in value.items()]
        return "{" + ",".join(fields) + "}"
    if isinstance(value, list):
        return "[" + ",".join(map(one_line, value)) + "]"
    if isinstance(value, (int, float)):
        return number_text(value)
    return json.dumps(value, ensure_ascii=False)


def one_line_each(values, indent):
    if not values:
        return "[]"
    lines = ",\n".join(" " * indent + value for value in values)
    return f"[\n{lines}\n{' ' * (indent - 1)}]"


def item_text(item, indent):
    """An item on one line, except that each stroke of a layer and each member of a group has its own."""
    members = {"ink": "strokes", "group": "items"}.get(item["type"])
    if members is None:
        return one_line(item)
    fields = []
    for key, value in item.items():
        if key != members:
            text = one_line(value)
        elif members == "strokes":
            text = one_line_each([one_line(stroke) for stroke in value], indent + 1)
        else:
            text = one_line_each([item_text(member, indent + 1) for member in value], indent + 1)
        fields.append(f"{json.dumps(key)}:{text}")
    return "{" + ",".join(fields) + "}"


def document_text(document):
    """The text of a document. Pages, items, and strokes each start a line, which keeps diffs readable."""
    fields = []
    for key, value in document.items():
        if key == "items":
            text = one_line_each([item_text(item, 2) for item in value], 2)
        elif key in ("pages", "bookmarks"):
            text = one_line_each([one_line(entry) for entry in value], 2)
        else:
            text = one_line(value)
        fields.append(f" {json.dumps(key)}:{text}")
    return "{\n" + ",\n".join(fields) + "\n}\n"


def canonical_json(value):
    """The form defined by RFC 8785. Hashes are computed from it."""
    if isinstance(value, dict):
        keys = sorted(value, key=lambda key: key.encode("utf-16-be", "surrogatepass"))
        fields = [f"{json.dumps(k, ensure_ascii=False)}:{canonical_json(value[k])}" for k in keys]
        return "{" + ",".join(fields) + "}"
    if isinstance(value, list):
        return "[" + ",".join(map(canonical_json, value)) + "]"
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return json.dumps(value, ensure_ascii=False)
    value = float(value)
    if value == 0:
        return "0"
    if 1e-6 <= abs(value) < 1e21:
        return number_text(value)
    digits, exponent = repr(value).split("e")
    return f"{digits.removesuffix('.0')}e{int(exponent):+d}"


def pack(document, compress=True):
    data = document_text(document).encode()
    return gzip.compress(data, 6, mtime=0) if compress else data


def read(path):
    if path.is_symlink():
        raise FormatError(f"{path.name} is a symbolic link")
    size = path.stat().st_size
    if size == 0:
        raise FormatError(f"{path.name} is empty, so it is damaged or not downloaded yet")
    if size > LARGEST_FILE:
        raise FormatError(f"{path.name} is too large")
    return path.read_bytes()


def unpack(data, name):
    if ".json.gz" not in name:
        return data
    try:
        decompressor = zlib.decompressobj(wbits=31)
        text = decompressor.decompress(data, LARGEST_FILE + 1)
    except zlib.error as error:
        raise FormatError(f"{name} can't be decompressed: {error}") from None
    if len(text) > LARGEST_FILE:
        raise FormatError(f"{name} is too large")
    if not decompressor.eof:
        raise FormatError(f"{name} is cut off")
    if decompressor.unused_data:
        raise FormatError(f"{name} has something after the compressed data")
    return text


def reject_constant(name):
    raise FormatError(f"{name} is not allowed")


def read_number(text):
    """The nearest double. Whole numbers are returned as integers, whether they are written as 1 or as 1.0."""
    value = float(text)
    if not math.isfinite(value):
        raise FormatError(f"{text} is too large")
    return int(value) if value.is_integer() and abs(value) <= 2**53 else value


def object_with_unique_keys(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise FormatError("an object has the same key twice")
    return fields


def is_size(value):
    return (
        isinstance(value, list)
        and len(value) == 2
        and all(isinstance(v, float) or is_integer(v) for v in value)
        and all(0 < v <= LARGEST_PAGE for v in value)
    )


def is_deletion_mark(value):
    return isinstance(value, dict) and is_clock(value.get("clock"))


def check_page_list_fields(document, name):
    pages, deleted = document.get("pages"), document.get("deletedPages", {})
    if not isinstance(pages, list) or not all(is_uuid(page_id) for page_id in pages):
        raise FormatError(f"{name} has no valid list of pages")
    if len(set(pages)) != len(pages):
        raise FormatError(f"{name} lists a page twice")
    if not isinstance(deleted, dict) or not all(
        is_uuid(page_id) and is_deletion_mark(mark) for page_id, mark in deleted.items()
    ):
        raise FormatError(f"{name} has an invalid deletion mark")


def parse(data, name, kind):
    """The document in the contents of a file. `kind` is "notetrove" or "notetrove-page"."""
    try:
        document = json.loads(
            unpack(data, name).decode(),
            parse_constant=reject_constant,
            parse_float=read_number,
            parse_int=read_number,
            object_pairs_hook=object_with_unique_keys,
        )
    except (UnicodeDecodeError, json.JSONDecodeError, RecursionError) as error:
        raise FormatError(f"{name} is not valid JSON: {error}") from None
    if not isinstance(document, dict) or document.get("format") != kind:
        raise FormatError(f"{name} is not a {kind} document")
    version = document.get("version")
    if not isinstance(version, str) or not re.fullmatch(r"[0-9]+\.[0-9]+", version):
        raise FormatError(f"{name} has no valid version")
    if version.split(".")[0] != VERSION.split(".")[0]:
        raise NewerVersionError(f"{name} has version {version}")
    if not is_clock(document.get("clock")):
        raise FormatError(f"{name} has no valid clock")
    if not is_uuid(document.get("id")):
        raise FormatError(f"{name} has no valid id")
    if kind == "notetrove":
        check_page_list_fields(document, name)
    elif not isinstance(document.get("items"), list):
        raise FormatError(f"{name} has no items")
    elif document.get("canvas") is not True and not is_size(document.get("size")):
        raise FormatError(f"{name} has no valid size and isn't a canvas")
    return document


def load(path, kind):
    path = Path(path)
    return parse(read(path), path.name, kind)


def page_files(package):
    """The page files by page id, and files with other names, such as copies made by a sync service."""
    named, others = {}, []
    for path in sorted(Path(package).glob("pages/*")):
        stem = path.name.removesuffix(".gz").removesuffix(".json")
        if stem == path.name or path.name.startswith("."):
            continue
        if UUID.fullmatch(stem):
            named.setdefault(stem, []).append(path)
        else:
            others.append(path)
    return named, others
