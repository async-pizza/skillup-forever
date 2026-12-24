import unittest

from gen_tools import category_items, generate

MASKS = {373: (3, 1), 374: (3, 3), 375: (3, 7), 162: (24, 4)}


def item(item_id, category, flags=0):
    return {"ID": str(item_id), "TotemCategoryID": str(category), "Flags_0": str(flags)}


def totems(spell, first=0, second=0, item_a=0, item_b=0):
    return {
        "SpellID": str(spell),
        "RequiredTotemCategoryID_0": str(first),
        "RequiredTotemCategoryID_1": str(second),
        "Totem_0": str(item_a),
        "Totem_1": str(item_b),
    }


class CategoryItemsTest(unittest.TestCase):
    def test_a_better_tool_of_the_same_type_follows_the_one_that_defines_the_category(self):
        items = category_items([item(3, 375), item(2, 374), item(1, 373), item(9, 162)], MASKS)
        self.assertEqual(items[373], [1, 2, 3])
        self.assertEqual(items[375], [3])
        self.assertEqual(items[162], [9])

    def test_a_deprecated_item_serves_nobody(self):
        self.assertEqual(category_items([item(1, 373, 0x10), item(2, 374)], MASKS)[373], [2])


class GenerateTest(unittest.TestCase):
    def test_each_requirement_keeps_its_own_list_and_only_known_recipes_are_listed(self):
        items = {373: [1, 2], 162: [9]}
        rows = [totems(10, 373, 162), totems(11, item_a=5), totems(12, 373), totems(13)]
        self.assertEqual(generate({10, 11, 13}, rows, MASKS, items), {10: [[1, 2], [9]], 11: [[5]]})


if __name__ == "__main__":
    unittest.main()
