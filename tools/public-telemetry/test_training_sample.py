import unittest
from ite_selected import TrainingSample


class TrainingSampleTests(unittest.TestCase):
    def test_excludes_holdout_prediction_and_unsupported(self):
        sample = TrainingSample(limit=8)
        for role, split, typed, expected in [
            ("ac", "holdout", "teh", "the"), ("pred", "train", "teh", "the"),
            ("ac", "train", "a", "a"), ("ac", "train", "two words", "words"),
            ("ac", "train", "word", "word"), ("ac", "train", "teh", "the"),
        ]:
            sample.observe(role, split, typed, expected, expected)
        self.assertEqual(sample.seen, 2)
        self.assertTrue(all(row["split"] == "train" for row in sample.rows))
        self.assertEqual([r["typed"] for r in sample.rows], ["word", "teh"])

    def test_bounded_deterministic_and_label_independent(self):
        a, b = TrainingSample(limit=5), TrainingSample(limit=5)
        for i in range(100):
            typed = "aa" + chr(97 + i // 26) + chr(97 + i % 26)
            a.observe("ac", "train", typed, "word", "word")
            b.observe("ac", "train", typed, "same", "same")
        self.assertEqual(a.seen, 100)
        self.assertEqual(len(a.rows), 5)
        self.assertEqual([r["typed"] for r in a.rows], [r["typed"] for r in b.rows])
        self.assertNotEqual([r["typed"] for r in a.rows], ["aaaa", "aaab", "aaac", "aaad", "aaae"])

    def test_invalid_limit(self):
        for limit in (0, 32769):
            with self.assertRaises(ValueError):
                TrainingSample(limit=limit)


if __name__ == "__main__":
    unittest.main()
