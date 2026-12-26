"""Checks notebooks: python3 -m notetrove <notebook>..."""

import sys

from .validation import check_notebook


def main(packages):
    if not packages:
        sys.exit(__doc__)
    failed = False
    for package in packages:
        report = check_notebook(package)
        for message in report.errors:
            print(f"error: {message}")
        for message in report.warnings:
            print(f"warning: {message}")
        print(f"{package}: {len(report.errors)} errors, {len(report.warnings)} warnings")
        failed |= bool(report.errors)
    return failed


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
