import unittest
from analyze import align, partition, analyze

class EditTests(unittest.TestCase):
    def test_direction_and_operations(self):
        self.assertEqual(align("cat","cot"),(1,(("substitute","a","o"),)))
        self.assertEqual(align("hello","helo"),(1,(("delete","l",""),)))
        self.assertEqual(align("helo","hello"),(1,(("insert","","l"),)))
        self.assertEqual(align("word","wrod"),(1,(("transpose","or","ro"),)))
    def test_multiple_and_identity(self):
        self.assertEqual(align("definitely","defnitly")[0],2)
        self.assertEqual(align("cat","cat"),(0,()))
        with self.assertRaises(ValueError): align("Cat","cat")
    def test_ambiguous_alignments_are_not_forced(self):
        self.assertEqual(align("ab","bc"),(2,None))
    def test_group_split_and_aggregate(self):
        train=next(str(i) for i in range(100) if partition(str(i))=="train")
        test=next(str(i) for i in range(100) if partition(str(i))=="holdout")
        def row(group,typed,intended,kind="M"):
            return {"Filename":group,"Misspelling":typed,"Correction":intended,"Type":kind}
        report=analyze([row(train,"helo","hello"),row(test,"cal","call"),row(test,"a","a"),row(train,"x","y","M2")])
        self.assertEqual(report["audit"]["type_M"],3)
        self.assertEqual(report["results"]["heldout_event_coverage"]["fraction"],1)
        self.assertEqual(report["results"]["train_events"],[{"operation":"delete","intended":"l","observed":"","count":1}])

if __name__=="__main__":
    unittest.main()
