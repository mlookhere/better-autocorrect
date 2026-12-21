import unittest
from calibrate import fit, probability, choose_threshold, evaluate, partition, validate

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

if __name__=="__main__":
    unittest.main()
