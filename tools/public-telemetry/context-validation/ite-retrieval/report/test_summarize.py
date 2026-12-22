import copy
import unittest
from summarize import summarize


class SummaryTests(unittest.TestCase):
    def setUp(self):
        self.acq = {"train_single_token_eligible": 10, "train_single_token_sample_cases": 10,
                    "train_single_token_sample_limit": 4096}
        report = {"accounting": {"cases": 10, "completeSearches": 3, "incompleteSearches": 5,
            "buckets": {"clean": 1, "guardedError": 1, "targetAbsent": 1, "outsideOSA": 1, "withinOSA": 6},
            "outcomes": dict.fromkeys(("completeBoth", "completeTwoOnly", "incompleteBothObserved",
                "incompleteOneOnlyObserved", "incompleteTwoOnlyObserved", "incompleteNoHitObserved"), 1)},
            "categories": {"identity": {"cases": 1}, "complex": {"cases": 9}}}
        a = report["accounting"]
        identity = copy.deepcopy(a)
        identity["cases"] = 1
        identity["completeSearches"] = identity["incompleteSearches"] = 0
        identity["buckets"] = dict.fromkeys(a["buckets"], 0) | {"clean": 1}
        identity["outcomes"] = dict.fromkeys(a["outcomes"], 0)
        complex_group = copy.deepcopy(a)
        complex_group["cases"] = 9
        complex_group["buckets"]["clean"] = 0
        report["categories"] = {"identity": identity, "complex": complex_group}
        self.reports = {"aosp-en": report, "aosp-en-us": copy.deepcopy(report)}

    def test_bounds(self):
        result = summarize(self.acq, self.reports)
        pack = result["packs"]["aosp-en"]
        self.assertEqual((pack["errorEvents"], pack["searchedErrors"], pack["oneEditHits"],
                          pack["twoEditObservedHits"], pack["twoEditRadiusUpperHits"],
                          pack["observedAdditionalHits"], pack["observedLostOneEditHits"]), (9, 8, 3, 4, 6, 2, 1))

    def test_category_mismatch(self):
        groups = self.reports["aosp-en-us"]["categories"]
        groups["extra"] = groups.pop("complex")
        with self.assertRaisesRegex(ValueError, "composition"):
            summarize(self.acq, self.reports)

    def test_missing_pack(self):
        self.reports.pop("aosp-en-us")
        with self.assertRaises(ValueError): summarize(self.acq, self.reports)

    def test_bad_sample(self):
        self.acq["train_single_token_eligible"] = 11
        with self.assertRaises(ValueError): summarize(self.acq, self.reports)

    def test_partition_mismatch(self):
        self.reports["aosp-en"]["accounting"]["outcomes"]["completeBoth"] = 0
        with self.assertRaises(ValueError): summarize(self.acq, self.reports)

    def test_clean_mismatch(self):
        self.reports["aosp-en"]["accounting"]["buckets"]["clean"] = 0
        with self.assertRaises(ValueError): summarize(self.acq, self.reports)

    def test_all_clean(self):
        for report in self.reports.values():
            a = report["accounting"]
            a["buckets"] = dict.fromkeys(a["buckets"], 0) | {"clean": 10}
            a["outcomes"] = dict.fromkeys(a["outcomes"], 0)
            a["completeSearches"] = a["incompleteSearches"] = 0
            report["categories"] = {"identity": copy.deepcopy(a)}
        pack = summarize(self.acq, self.reports)["packs"]["aosp-en"]
        self.assertEqual(pack["errorEvents"], 0)
        self.assertEqual(pack["twoEditRadiusUpperHits"], 0)


    def test_negative_count(self):
        a = self.reports["aosp-en"]["accounting"]
        a["buckets"]["targetAbsent"] = -1
        a["buckets"]["outsideOSA"] = 3
        with self.assertRaisesRegex(ValueError, "integer count"):
            summarize(self.acq, self.reports)

    def test_noninteger_count(self):
        for value in (True, 10.0, "10"):
            with self.subTest(value=value):
                self.acq["train_single_token_eligible"] = value
                with self.assertRaisesRegex(ValueError, "integer count"):
                    summarize(self.acq, self.reports)

    def test_impossible_completion(self):
        a = self.reports["aosp-en"]["accounting"]
        a["completeSearches"], a["incompleteSearches"] = 1, 7
        with self.assertRaisesRegex(ValueError, "partition"):
            summarize(self.acq, self.reports)

    def test_category_totals_mismatch(self):
        group = self.reports["aosp-en"]["categories"]["complex"]
        group["buckets"]["targetAbsent"] = 2
        group["buckets"]["outsideOSA"] = 0
        with self.assertRaisesRegex(ValueError, "category partitions"):
            summarize(self.acq, self.reports)

    def test_unexpected_outcome(self):
        self.reports["aosp-en"]["accounting"]["outcomes"]["extra"] = 0
        with self.assertRaisesRegex(ValueError, "partition keys"):
            summarize(self.acq, self.reports)


if __name__ == "__main__": unittest.main()
