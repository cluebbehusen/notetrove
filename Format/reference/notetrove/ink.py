"""The number channels of a stroke. See section 6 of the specification."""

import itertools
import math

from .documents import is_integer

SCALES = {
    "x": 100,
    "y": 100,
    "t": 1000,
    "w": 1000,
    "h": 1000,
    "angle": 1000,
    "altitude": 1000,
    "force": 1000,
    "opacity": 1000,
    "spread": 1000,
    "threshold": 1000,
    "jitter": 1000,
}
REQUIRED = ("x", "y", "w")
DEFAULTS = {
    "t": 0,
    "angle": 0,
    "altitude": round(math.pi / 2 * 1000),
    "force": 1000,
    "opacity": 1000,
    "spread": 1000,
    "threshold": 0,
    "jitter": 0,
}


LARGEST_VALUE = 1_000_000
MOST_POINTS = 100_000


def channel_steps(stroke, name):
    """The value at every point as an integer, before it is divided by the scale. None if it is damaged."""
    count = stroke.get("n")
    channel = stroke.get(name, stroke.get("w") if name == "h" else DEFAULTS.get(name))
    if not is_integer(count) or not 1 <= count <= MOST_POINTS:
        return None
    if is_integer(channel):
        steps = [channel] * count
    elif isinstance(channel, list) and len(channel) == count and all(map(is_integer, channel)):
        steps = list(itertools.accumulate(channel))
    else:
        return None
    return steps if all(abs(step) <= LARGEST_VALUE * SCALES[name] for step in steps) else None
