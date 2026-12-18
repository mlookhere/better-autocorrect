import io
import unittest
from zipfile import ZipFile
from full_corpora import kind, split_for, rows

class FullCorpusTests(unittest.TestCase):
    def test_error_categories(self):
        for a,b,k in [("dont","don't","apostrophe"),("alot","a lot","spacing"),("cat","cot","substitution"),("teh","the","transposition"),("helo","hello","missing"),("helllo","hello","extra"),("same","same","identity"),("abc","xyz","complex")]:
            self.assertEqual(kind(a,b),k)
    def test_documented_and_generated_headers(self):
        archive=io.BytesIO()
        with ZipFile(archive,"w") as z:
            z.writestr("documented.csv","TEST_SECTION_ID,TYPED WORD,ORIGINAL WORD\n1,dont,don't\n")
            z.writestr("generated.csv","TEST_SECTION_ID,TYPED_WORD,ORIGINAL_WORD\n1,dont,don't\n")
            z.writestr("ambiguous.csv","TYPED WORD,TYPED_WORD\na,b\n")
        with ZipFile(archive) as z:
            for name in ("documented.csv","generated.csv"):
                values=list(rows(z,z.getinfo(name),["TEST_SECTION_ID","TYPED_WORD","ORIGINAL_WORD"]))
                self.assertEqual(values,[{"TEST_SECTION_ID":"1","TYPED_WORD":"dont","ORIGINAL_WORD":"don't"}])
            with self.assertRaises(ValueError):
                list(rows(z,z.getinfo("ambiguous.csv"),["TYPED_WORD"]))

    def test_participant_grouping(self):
        self.assertEqual(split_for("same"),split_for("same"))
        self.assertEqual({split_for(str(i)) for i in range(100)},{"train","holdout"})

if __name__=="__main__": unittest.main()
