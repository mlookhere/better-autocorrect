import io
import unittest
from zipfile import ZipFile
from acquire import segments, summarize_text, members

class AcquisitionTests(unittest.TestCase):
    def test_contractions_and_boundaries(self):
        self.assertEqual(list(segments("I don’t know. You're here! test 123 again")),
                         [["i","don't","know"],["you're","here"],["test"],["again"]])
    def test_split_duplicate_and_no_raw_text(self):
        data=io.BytesIO()
        with ZipFile(data,"w") as z:
            for i in range(50):
                z.writestr(f"doc{i}.txt",f"I don't know. We aren't ready. Number {i}.")
            z.writestr("duplicate.txt","I don't know. We aren't ready. Number 0.")
            z.writestr("README.txt","not a document")
        report=summarize_text(data.getvalue())
        self.assertEqual(report["duplicates"],1)
        self.assertEqual(sum(v["documents"] for v in report["splits"].values()),50)
        self.assertEqual(sum(v["contractions"]["don't"] for v in report["splits"].values()),50)
        self.assertEqual(sum(v["pairs"]["i don't"] for v in report["splits"].values()),50)
    def test_member_bounds(self):
        data=io.BytesIO()
        with ZipFile(data,"w") as z:
            z.writestr("large.txt",b"x"*(16*1024*1024+1))
        with ZipFile(data) as z:
            with self.assertRaises(ValueError): members(z)

if __name__=="__main__": unittest.main()
