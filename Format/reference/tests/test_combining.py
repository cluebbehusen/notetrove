import time
import unittest

from notetrove.combining import bounds, combine

from .builders import page, stroke, stroke_ids

OLD = stroke("00000001", 10, 10)
LEFT = stroke("0000000a", 100, 100)
RIGHT = stroke("0000000b", 300, 100)


class CombiningTests(unittest.TestCase):
    def test_strokes_in_different_places_are_combined(self):
        combined = combine(page(OLD, LEFT), page(OLD, RIGHT))
        self.assertEqual(stroke_ids(combined), ["00000001", "0000000b", "0000000a"])

    def test_each_side_keeps_its_order(self):
        lower_left, lower_right = stroke("0000000c", 100, 300), stroke("0000000d", 300, 300)
        combined = combine(page(OLD, LEFT, lower_left), page(OLD, RIGHT, lower_right))
        order = stroke_ids(combined)
        self.assertLess(order.index("0000000a"), order.index("0000000c"))
        self.assertLess(order.index("0000000b"), order.index("0000000d"))

    def test_new_strokes_need_a_gap(self):
        right_edge = 100 + 20 + 1
        for gap, expected in ((6, True), (5, False), (-15, False)):
            neighbor = stroke("0000000b", right_edge + gap + 1, 100)
            with self.subTest(gap=gap):
                self.assertEqual(combine(page(LEFT), page(neighbor)) is not None, expected)

    def test_a_new_stroke_may_cross_an_old_one(self):
        highlight = stroke("0000000b", 8, 8, size=24)
        self.assertIsNotNone(combine(page(OLD, LEFT), page(OLD, highlight)))

    def test_other_changes_prevent_combining(self):
        text = {"type": "text", "id": "eeeeeeee-0000-4000-8000-000000000001", "frame": [0, 0, 9, 9]}
        with_text = page(OLD, RIGHT)
        with_text["items"].append(text)
        renamed_layer = page(OLD, RIGHT)
        renamed_layer["items"][0]["role"] = "highlight"
        changes = {
            "erased a stroke": page(RIGHT, erased=["00000001"]),
            "changed a color": page({**OLD, "color": "#FF0000FF"}, RIGHT),
            "moved a stroke": page({**OLD, "transform": [1, 0, 0, 1, 5, 0]}, RIGHT),
            "changed the paper": page(OLD, RIGHT, background={"color": "#EEEEEEFF"}),
            "used the same id": page(OLD, {**RIGHT, "id": LEFT["id"]}),
            "set an unknown field": page(OLD, RIGHT, future=1),
            "used the same id for something else": page({**OLD, "ext": {"a": 1}}, RIGHT),
            "added text": with_text,
            "changed the layer": renamed_layer,
        }
        for name, other in changes.items():
            with self.subTest(name):
                self.assertIsNone(combine(page(OLD, LEFT), other))
                self.assertIsNone(combine(other, page(OLD, LEFT)))

    def test_true_and_one_are_different(self):
        first, second = ({**OLD, "ext": {"a": value}} for value in (True, 1))
        self.assertIsNone(combine(page(first, LEFT), page(second, RIGHT)))

    def test_erased_strokes_of_both_sides_are_remembered(self):
        first = page(LEFT, erased=["00000001"])
        second = page(RIGHT, erased=["00000001", "00000002"])
        self.assertEqual(combine(first, second)["erased"], ["00000001", "00000002"])

    def test_a_stroke_that_is_missing_but_not_listed_as_erased_returns(self):
        self.assertIn("00000001", stroke_ids(combine(page(OLD, LEFT), page(RIGHT))))

    def test_bounds_include_width_and_transform(self):
        self.assertEqual(bounds(stroke("0000000a", 0, 0)), (-2000, -2000, 42000, 42000))
        turned = stroke("0000000a", 0, 0, transform=[0, 2, -1, 0, 50, 0])
        self.assertEqual(bounds(turned), (58000, -4000, 102000, 84000))

    def test_the_gap_is_measured_without_rounding(self):
        dots = [
            {**LEFT, "id": name, "n": 1, "x": x, "y": 0} for name, x in (("0000000a", 3), ("0000000b", 803))
        ]
        self.assertIsNotNone(combine(*map(page, dots)))

    def test_damaged_strokes_prevent_combining(self):
        for changes in (
            {"x": [1]},
            {"n": 0},
            {"n": 10**15, "x": 1, "y": 1},
            {"w": None},
            {"x": [10**9, 0]},
            {"transform": [1, 0]},
            {"id": "wrong"},
            {"x": 0.5},
        ):
            with self.subTest(changes):
                self.assertIsNone(combine(page(LEFT), page({**RIGHT, **changes})))
        self.assertIsNone(combine(page(LEFT), page(RIGHT, RIGHT)))
        for erased in (True, ["wrong"], [1]):
            self.assertIsNone(combine(page(LEFT), page(RIGHT, erased=erased)))

    def test_a_new_stroke_cannot_share_its_id_with_another_layer(self):
        first, second = page(LEFT), page()
        for side in (first, second):
            side["items"].append(
                {**side["items"][0], "id": "eeeeeeee-0000-4000-8000-000000000001", "strokes": [LEFT]}
            )
        self.assertIsNone(combine(first, second))
        self.assertIsNone(combine(second, first))

    def test_many_new_strokes_are_combined_quickly(self):
        def side(x, first_id):
            steps = [1] * 99
            return page(
                *(
                    {**LEFT, "id": f"{first_id + i:08x}", "n": 100, "x": [x, *steps], "y": [i, *steps]}
                    for i in range(200)
                )
            )

        start = time.perf_counter()
        self.assertIsNotNone(combine(side(0, 0), side(10_000, 1000)))
        self.assertLess(time.perf_counter() - start, 1)

    def test_unknown_items_are_left_alone(self):
        for strokes in ([{"id": "00000001"}], "draft"):
            unknown = {"type": "future", "id": "eeeeeeee-0000-4000-8000-000000000001", "strokes": strokes}
            first, second = page(LEFT, erased=["00000001"]), page(RIGHT)
            for side in (first, second):
                side["items"].append(unknown)
            combined = combine(first, second)
            self.assertEqual(combined["items"][1], unknown)
            self.assertEqual(combined["erased"], ["00000001"])
