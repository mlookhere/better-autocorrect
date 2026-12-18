import unittest
from full_corpora import kind, split_for

class FullCorpusTests(unittest.TestCase):
    def test_error_categories(self):
        for a,b,k in [("dont","don't","apostrophe"),("alot","a lot","spacing"),("cat","cot","substitution"),("teh","the","transposition"),("helo","hello","missing"),("helllo","hello","extra"),("same","same","identity"),("abc","xyz","complex")]:
            self.assertEqual(kind(a,b),k)
    def test_participant_grouping(self):
        self.assertEqual(split_for("same"),split_for("same"))
        self.assertEqual({split_for(str(i)) for i in range(100)},{"train","holdout"})

if __name__=="__main__": unittest.main()
