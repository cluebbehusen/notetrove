"""Version vectors: one counter per device, so that two versions can be compared without trusting clocks."""

LARGEST_COUNTER = 2**53 - 1


def compare(a, b):
    """Returns how version `a` relates to version `b`: "same", "newer", "older", or "conflict"."""
    devices = a.keys() | b.keys()
    ahead = any(a.get(d, 0) > b.get(d, 0) for d in devices)
    behind = any(a.get(d, 0) < b.get(d, 0) for d in devices)
    if ahead and behind:
        return "conflict"
    if ahead:
        return "newer"
    return "older" if behind else "same"


def join(a, b):
    return {d: max(a.get(d, 0), b.get(d, 0)) for d in sorted(a.keys() | b.keys())}


def advance(clock, device, floor=None):
    """The clock after an edit by `device`. Its counter also exceeds the one in `floor`.

    At the highest counter it stays the same. The edit is then settled like a conflict, which loses nothing.
    """
    highest = max(clock.get(device, 0), (floor or {}).get(device, 0))
    return {**clock, device: min(highest + 1, LARGEST_COUNTER)}
