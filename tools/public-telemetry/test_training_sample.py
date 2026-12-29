import unittest
from ite_selected import TrainingSample
from full_corpora import training_fold


class TrainingSampleTests(unittest.TestCase):
    def test_excludes_holdout_prediction_and_unsupported(self):
        sample = TrainingSample(limit=8)
        for role, split, typed, expected in [
            ("ac", "holdout", "teh", "the"), ("pred", "train", "teh", "the"),
            ("ac", "train", "a", "a"), ("ac", "train", "two words", "words"),
            ("ac", "train", "word", "word"), ("ac", "train", "teh", "the"),
        ]:
            sample.observe(role, split, typed, expected, expected, 2)
        self.assertEqual(sample.seen, 2)
        self.assertTrue(all(row["split"] == "train" and row["fold"] == 2 for row in sample.rows))
        self.assertEqual([r["typed"] for r in sample.rows], ["word", "teh"])

    def test_bounded_deterministic_and_label_independent(self):
        a, b = TrainingSample(limit=5), TrainingSample(limit=5)
        for i in range(100):
            typed = "aa" + chr(97 + i // 26) + chr(97 + i % 26)
            a.observe("ac", "train", typed, "word", "word", i % 5)
            b.observe("ac", "train", typed, "same", "same", i % 5)
        self.assertEqual(a.seen, 100)
        self.assertEqual(len(a.rows), 5)
        self.assertEqual([r["typed"] for r in a.rows], [r["typed"] for r in b.rows])
        self.assertNotEqual([r["typed"] for r in a.rows], ["aaaa", "aaab", "aaac", "aaad", "aaae"])

    def test_fold_is_stable_and_bounded(self):
        self.assertEqual(training_fold("participant"), training_fold("participant"))
        self.assertEqual({training_fold(str(i)) for i in range(100)}, set(range(5)))
        with self.assertRaises(ValueError):
            TrainingSample().observe("ac", "train", "teh", "the", "the", 5)

    def test_invalid_limit(self):
        for limit in (0, 32769):
            with self.assertRaises(ValueError):
                TrainingSample(limit=limit)


if __name__ == "__main__":
    unittest.main()
