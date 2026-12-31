"""Draws covers as pictures: covers.py <folder with SVG files> <folder for the pictures>"""

import io
import json
import shutil
import sys
import tempfile
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import resvg_py
from PIL import Image

# Twice the width of the largest card in the library, in pixels.
WIDTH = 600


def draw(source, target):
    picture = Image.open(io.BytesIO(resvg_py.svg_to_bytes(svg_path=str(source), width=WIDTH)))
    picture.convert("RGB").save(target, quality=84, method=6)


def main(source, target):
    catalog = json.loads((source / "covers.json").read_text())
    names = [cover["id"] for collection in catalog["collections"] for cover in collection["covers"]]
    target.parent.mkdir(parents=True, exist_ok=True)
    # The old pictures stay until all new ones are there.
    with tempfile.TemporaryDirectory(dir=target.parent) as folder:
        new = Path(folder) / target.name
        new.mkdir()
        shutil.copy(source / "covers.json", new)
        with ProcessPoolExecutor() as pool:
            list(pool.map(draw, [source / f"{n}.svg" for n in names], [new / f"{n}.webp" for n in names]))
        shutil.rmtree(target, ignore_errors=True)
        new.rename(target)


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
