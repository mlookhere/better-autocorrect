import unittest

from verify_live_english import derive, verify
from pathlib import Path


class VerifyEnglishTests(unittest.TestCase):
    def setUp(self):
        self.sources = {
            "unigrams": b"ngram,freq,cumshare\ncolor,40,0.2\ncolour,30,0.3\nthe,100,0.4\nXYZ,5,0.5\n",
            "bigrams": b"ngram,freq\nthe color,20\nthe colour,15\nthe missing,2\n",
            "us": b"the\ncolor\n",
            "gb": b"the\ncolour\n",
            "ca": b"the\ncolour\n",
            "au": b"the\ncolour\n",
            "notice": b"test notice\n",
        }

    def test_separates_validity_and_frequency(self):
        assets, counts = derive(self.sources)
        self.assertEqual(assets["validity/candidates.txt"], b"color\nthe\n")
        self.assertEqual(assets["validity/protected-dialects.txt"], b"color\ncolour\nthe\n")
        self.assertEqual(assets["fiction/bigrams.tsv"], b"the\tcolor\t20\nthe\tcolour\t15\n")
        self.assertEqual(counts["unigram_rejected"], 1)
        self.assertEqual(counts["bigram_rejected"], 1)
        self.assertEqual(counts["union_words"], 3)
        self.assertEqual(assets["validity/Copyright"], self.sources["notice"])

    def test_rejects_duplicate_or_inconsistent_pair(self):
        for row in (b"the color,2\n", b"color colour,31\n"):
            with self.subTest(row=row):
                changed = dict(self.sources, bigrams=self.sources["bigrams"] + row)
                with self.assertRaises(ValueError):
                    derive(changed)

    def test_rejects_duplicate_word_and_bad_header(self):
        for data in (self.sources["unigrams"] + b"color,1,0.5\n", b"wrong\ncolor,2,0.1\n"):
            with self.assertRaises(ValueError):
                derive(dict(self.sources, unigrams=data))

    def test_rejects_unpinned_input_before_reading_assets(self):
        with self.assertRaisesRegex(ValueError, "source pin mismatch"):
            verify(Path("nonexistent"), self.sources)


if __name__ == "__main__":
    unittest.main()
