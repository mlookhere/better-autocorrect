import unittest
from generate import distance, make_fixtures
from evidence import upper_bound, summarize

class ScaledTests(unittest.TestCase):
    def test_distance(self):
        self.assertEqual(distance("defnitly","definitely"),2)
        self.assertEqual(distance("wrod","word"),1)
        self.assertEqual(distance("word","word"),0)
    def test_deterministic_disjoint_groups_and_exact_errors(self):
        words={f"test{a}{b}{c}" for a in "abcdefgh" for b in "abcdefgh" for c in "abcdefgh"}
        prev={w:"the" for w in words}
        excluded={"testaaa","testbbb"}
        a=make_fixtures(words,prev,excluded,20)
        b=make_fixtures(set(reversed(sorted(words))),prev,excluded,20)
        self.assertEqual(a,b)
        self.assertEqual(len(a["calibration"]),40)
        self.assertEqual(len(a["evaluation"]),40)
        for key in ("typed","intended"):
            self.assertTrue({r[key] for r in a["calibration"]}.isdisjoint(r[key] for r in a["evaluation"]))
        for rows in a.values():
            self.assertEqual(len({r["typed"] for r in rows}),len(rows))
            for row in rows:
                self.assertNotIn(row["typed"],excluded)
                expected=0 if row["category"].startswith("clean") else 2 if row["category"]=="two-edit" else 1
                self.assertEqual(distance(row["typed"],row["intended"]),expected)
    def test_zero_error_bound_and_minimum_evidence(self):
        self.assertAlmostEqual(upper_bound(0,52),1-.05**(1/52))
        self.assertGreater(upper_bound(0,94),.002)
        self.assertLessEqual(upper_bound(0,1497),.002)
        self.assertGreater(upper_bound(0,1496),.002)
        self.assertAlmostEqual(upper_bound(1,2),.95**.5)
    def test_quality_not_release_approval(self):
        counts={"replacements":200,"correctReplacements":200,"clean":2000,"falseCleanReplacements":0,"typos":300,"wrongTypoReplacements":0,"total":2300}
        result=summarize(counts)
        self.assertTrue(result["statistical_thresholds_met"])
        self.assertFalse(result["release_ready"])
        with self.assertRaises(ValueError):
            summarize({**counts,"wrongTypoReplacements":1})

if __name__=="__main__":
    unittest.main()
