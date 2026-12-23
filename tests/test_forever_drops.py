import unittest

from scripts.build_forever_drops import BETA_KEY, counts, generate


def bucket(kills, lootable, opened, items):
    return dict(kills=kills, lootable=lootable, opened=opened,
                items={str(i): {"drops": n, "qty": n * 5} for i, n in items.items()})


class ForeverDropsTest(unittest.TestCase):
    def test_groups_and_beta(self):
        mob = {"from": {BETA_KEY: 3}, "buckets": {
            "1": bucket(15, 14, 11, {2: 4, 3: 2, 4: 1}),
            "2": bucket(5, 3, 2, {2: 1}),
        }}
        beta = {"buckets": {"1": bucket(3, 3, 3, {2: 2, 4: 1, 5: 1})}}
        self.assertEqual(counts(mob, beta), "17 14 10 2:3 3:2")
        with self.assertRaises(ValueError):
            counts(mob)
        mob["from"] = {}
        self.assertEqual(counts(mob, beta), "20 17 13 2:5 3:2 4:1")

    def test_small_and_bad_samples(self):
        for n in [0, 9]:
            self.assertIsNone(counts({"from": {}, "buckets": {"1": bucket(12, 10, n, {2: n})}}))
        with self.assertRaises(ValueError):
            counts({"from": {}, "buckets": {"1": bucket(12, 10, 10, {2: 11})}})

    def test_numeric_only(self):
        data = {"license": "CC-BY-SA-4.0", "imports": [], "attribution": "Test data", "mobs": {
            "7": {"from": {"source_id": 12}, "name": "test_mob",
                  "buckets": {"1": bucket(12, 11, 10, {3: 2})}}
        }}
        output = generate(data, {})
        self.assertIn('[7] = "12 11 10 3:2"', output)
        self.assertNotIn("test_mob", output)
        self.assertNotIn("source_id", output)
