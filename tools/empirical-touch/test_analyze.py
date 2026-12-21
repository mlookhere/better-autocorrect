import unittest
from analyze import fit, predict, split, confusion, substitution_costs, evaluate

class TouchTests(unittest.TestCase):
    centers={"a":(0.,0.),"b":(1.,0.)}

    def test_participant_disjoint(self):
        train,test=split([("user01","a",0,0),("user13","b",1,0)])
        self.assertEqual(len(train),1)
        self.assertEqual(len(test),1)
        self.assertNotEqual(train[0][0],test[0][0])

    def test_offset_can_recover_boundary_error(self):
        train=[("user01","a",.6,0)]*100+[("user01","b",1.6,0)]*100
        model=fit(train,self.centers)
        self.assertEqual(predict(.6,0,self.centers),"b")
        self.assertEqual(predict(.6,0,self.centers,model,True),"a")
        self.assertGreaterEqual(model["variance"][0],.025)
        report=evaluate([("user13","a",.6,0)],self.centers,model)
        self.assertEqual(report["per_key"]["correct"],1)

    def test_directional_confusion_and_smoothing(self):
        matrix=confusion([("user01","a",.1,0)]*8+[("user01","a",.9,0)]*2+
                         [("user01","b",1.,0)]*10,self.centers)
        costs=substitution_costs(matrix)
        self.assertEqual(matrix["a"]["b"],2)
        self.assertEqual(matrix["b"]["a"],0)
        self.assertEqual(costs["a"]["a"],0)
        self.assertLess(costs["a"]["b"],costs["b"]["a"])

    def test_empty_data_rejected(self):
        with self.assertRaises(ValueError):
            fit([],self.centers)

if __name__=="__main__":
    unittest.main()
