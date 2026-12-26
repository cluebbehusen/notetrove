import json
import unittest
from pathlib import Path

from notetrove.merging import Notebook, merge

CASES = Path(__file__).resolve().parents[2] / "merge-cases.jsonl"


def load_notebook(fields):
    return Notebook(fields["pageList"], fields["pages"])


class MergeCaseTests(unittest.TestCase):
    def test_every_case_gives_the_expected_result_both_ways(self):
        for line in CASES.read_text(encoding="utf-8").strip().split("\n"):
            case = json.loads(line)
            for first, second in (("a", "b"), ("b", "a")):
                with self.subTest(case["name"], first=first):
                    merged = merge(load_notebook(case[first]), load_notebook(case[second]))
                    self.assertEqual(merged.pages, case["expected"]["pages"])
                    self.assertEqual(merged.page_list, case["expected"]["pageList"])
