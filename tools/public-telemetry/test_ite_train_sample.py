import hashlib
import unittest
from ite_train_sample import CAP, TrainSample


def word(i):
    return "x" + "".join(chr(97 + (i // 26**p) % 26) for p in range(3))


class TrainSampleTests(unittest.TestCase):
    def test_reference_sort_and_bound(self):
        for size in (0, 1, 17, 4095, 4096, 4097, 10000):
            for cap in (1, 17, CAP):
                with self.subTest(size=size, cap=cap):
                    sample = TrainSample(cap)
                    for i in range(size):
                        sample.observe("ac", "train", word(i), "ignored", "word")
                        self.assertLessEqual(len(sample._heap), cap)
                    expected = sorted(sorted(range(size), key=lambda i: hashlib.sha256(
                        f"ite-train-retrieval-v1:{i}".encode()).digest())[:cap])
                    self.assertEqual(sample.eligible, size)
                    self.assertEqual([r["typed"] for r in sample.words()], [word(i) for i in expected])

    def test_split_and_eligibility(self):
        sample = TrainSample()
        for role, split, typed, intended in [
            ("ac", "holdout", "holdout", "word"), ("pred", "train", "predict", "word"),
            ("ac", "train", "ab", "abc"), ("ac", "train", "a"*33, "abc"),
            ("ac", "train", "abc", ""), ("ac", "train", "abc", "a"*33),
            ("ac", "train", "a b", "abc"), ("ac", "train", "abc", "café"),
            ("ac", "train", "Abc", "abc"), ("ac", "train", "abc", "a"),
            ("ac", "train", "a"*32, "b"*32), ("ac", "train", "abc", "abc"),
            ("ac", "train", "abc", "abc")]:
            sample.observe(role, split, typed, "ignored", intended)
        self.assertEqual(sample.eligible, 4)
        self.assertEqual(sample.words(), [
            {"typed":"abc", "intended":"a"}, {"typed":"a"*32, "intended":"b"*32},
            {"typed":"abc", "intended":"abc"}, {"typed":"abc", "intended":"abc"}])

    def test_label_independence(self):
        first, second = TrainSample(17), TrainSample(17)
        for i in range(1000):
            first.observe("ac", "train", word(i), "correct", word(i))
            second.observe("ac", "train", word(i), "wrong", "abc")
        self.assertEqual([r["typed"] for r in first.words()], [r["typed"] for r in second.words()])

    def test_invalid_limit(self):
        for cap in (-1, 0, CAP+1):
            with self.assertRaises(ValueError):
                TrainSample(cap)


if __name__ == "__main__":
    unittest.main()
