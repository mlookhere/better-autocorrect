import unittest
from evaluate_next_word_live_english import evaluate


class NextWordEvaluationTests(unittest.TestCase):
    def test_counts_coverage_ties_and_matched_baseline(self):
        u = {("a",): 50, ("b",): 20, ("c",): 10, ("d",): 40}
        train = {("a", "b"): 5, ("a", "c"): 5, ("a", "x"): 20}
        ev = {("a", "b"): 3, ("a", "c"): 2, ("a", "d"): 4, ("z", "b"): 1}
        report = evaluate(u, train, set("abcd"), set("abcd"), ev, 12)
        self.assertEqual(report["offered_pairs"], 9)
        self.assertEqual(report["top_k_hits"], [3, 5, 5])
        self.assertEqual(report["global_top_k_hits_same_contexts"], [0, 4, 7])
        self.assertEqual(report["omitted_pairs"], 2)
        self.assertEqual(report["top_two_hit_lower_bound_all_observed"], 5/12)
        self.assertFalse(report["automatic_approved"])

    def test_no_offered_context(self):
        report = evaluate({("a",): 3}, {}, {"a"}, {"a"}, {("z", "a"): 2}, 2)
        self.assertIsNone(report["top_two_hit_fraction_offered"])
        self.assertEqual(report["top_k_hits"], [0, 0, 0])

    def test_reject_inconsistent_denominator(self):
        with self.assertRaises(ValueError):
            evaluate({("a",): 3}, {}, {"a"}, {"a"}, {("a", "a"): 2}, 1)


if __name__ == "__main__":
    unittest.main()
