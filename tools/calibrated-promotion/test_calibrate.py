import unittest
from calibrate import fit, probability, choose_threshold, evaluate, partition, validate, choose_family_policy, family_evaluate

def row(i, good=True):
    return {"id":str(i),"group":"word"+str(i//2),"category":"test","clean":False,
            "eligible":True,"correct":good,"edits":1 if good else 2,
            "features":[float(good)*8, float(good)*5,1,1 if good else 2,2,8,6,3]}

class CalibrationTests(unittest.TestCase):
    def test_model_learns_direction(self):
        data=[row(i,i%2==0) for i in range(100)]
        model=fit(data)
        self.assertGreater(probability(model,row(0)),probability(model,row(1,False)))
        self.assertEqual(model,fit(data))
    def test_group_split(self):
        train,selection=partition([row(i) for i in range(100)])
        self.assertTrue(train and selection)
        self.assertFalse({r["group"] for r in train}&{r["group"] for r in selection})
    def test_insufficient_evidence_abstains(self):
        model=fit([row(i,i%2==0) for i in range(100)])
        self.assertEqual(choose_threshold(model,[row(i) for i in range(10)]),1.01)
        self.assertEqual(evaluate(model,1.01,[row(1)])["replacements"],0)
    def test_invalid_features(self):
        with self.assertRaises(ValueError):
            validate([{**row(1),"features":[float("nan")]*8}])
    def test_exact_bound_selection(self):
        model=fit([row(i,i%2==0) for i in range(100)])
        data=[row(i) for i in range(200)]
        threshold=choose_threshold(model,data)
        self.assertLessEqual(threshold,.99)
        self.assertEqual(evaluate(model,threshold,data)["correct"],200)

class FamilyPolicyTests(unittest.TestCase):
    def model(self):
        # A fixed high score isolates selection accounting from fitting.
        return {"mean":[0]*8,"scale":[1]*8,"weights":[8]+[0]*8}

    def rows(self, clean_count):
        first = [row(i) for i in range(200)]
        second = [{**row(i), "edits":2} for i in range(200,210)]
        clean = [{**row(i), "clean":True,"eligible":False,"correct":False,
                  "edits":0,"features":[]} for i in range(210,210+clean_count)]
        return first + second + clean

    def test_family_abstention_and_joint_clean_denominator(self):
        model = self.model()
        rows = self.rows(1500)
        policy = choose_family_policy(model, rows)
        self.assertLessEqual(policy["exploratory_thresholds"]["1"], .99)
        self.assertEqual(policy["exploratory_thresholds"]["2"], 1.01)
        self.assertTrue(policy["selection_joint_bounds_met"])
        report = family_evaluate(model, policy["joint_safety_thresholds"], rows)
        self.assertEqual(report["replacements"], 200)
        self.assertEqual(report["clean"], 1500)
        self.assertEqual(report["candidate_families"]["2"]["eligible_candidates"], 10)
        self.assertEqual(report["candidate_families"]["2"]["replacements"], 0)
        self.assertEqual(report["false_clean"], 0)

    def test_insufficient_clean_opportunities_block_joint_policy(self):
        model = self.model()
        rows = self.rows(750)
        policy = choose_family_policy(model, rows)
        self.assertFalse(policy["selection_joint_bounds_met"])
        self.assertEqual(policy["joint_safety_thresholds"], {"1":1.01,"2":1.01})
        exploratory = family_evaluate(model, policy["exploratory_thresholds"], rows)
        self.assertEqual(exploratory["correct"],200)
        self.assertGreater(exploratory["false_clean_upper_95"], .002)
        self.assertEqual(policy["selection_minimum_clean_zero_failures"],1497)
        self.assertEqual(family_evaluate(model, policy["joint_safety_thresholds"], rows)["replacements"],0)

    def test_missing_clean_and_missing_replacements_fail_closed(self):
        model = self.model()
        policy = choose_family_policy(model, self.rows(0))
        self.assertFalse(policy["selection_joint_bounds_met"])
        report = family_evaluate(model, {"1":1.01,"2":1.01}, self.rows(1500))
        self.assertIsNone(report["precision_lower_95"])
        self.assertFalse(report["joint_bounds_met"])

if __name__=="__main__":
    unittest.main()
