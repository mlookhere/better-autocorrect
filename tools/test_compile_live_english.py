import hashlib
from pathlib import Path
import tempfile
import unittest

from compile_live_english import compile_counts


class CompileCountsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "cc0.tsv"

    def compile(self, rows):
        data = "".join(rows).encode()
        self.path.write_bytes(data)
        return compile_counts(self.path, hashlib.sha256(data).hexdigest())

    def test_counts_dedup_and_language(self):
        words, pairs, manifest = self.compile([
            "1\teng\tI like apples.\t2020-01-01\n",
            "2\teng\tI like pears.\t2020-01-01\n",
            "3\teng\tI like apples.\t2020-01-01\n",
            "4\tfra\tI like pears.\t2020-01-01\n",
        ])
        self.assertEqual(words, b"apples\t1\ni\t2\nlike\t2\npears\t1\n")
        self.assertEqual(pairs, b"i\tlike\t2\n")
        self.assertEqual(manifest["unique_english_sentences"], 2)
        self.assertFalse(manifest["automatic_approved"])
        self.assertEqual(manifest["unigram_sha256"], hashlib.sha256(words).hexdigest())

    def test_no_cross_punctuation_or_invalid_tokens(self):
        words, pairs, manifest = self.compile([
            "1\teng\twe go, then stay x123 here.\t2020\n",
            "2\teng\twe go, then stay HTTP here!\t2020\n",
        ])
        self.assertEqual(pairs, b"then\tstay\t2\nwe\tgo\t2\n")
        self.assertNotIn(b"http", words)
        self.assertNotIn(b"x123", words)
        self.assertEqual(manifest["observed_pairs"], 4)

    def test_order_independent(self):
        rows = ["1\teng\twe go now.\t2020\n", "2\teng\twe go soon.\t2020\n"]
        a = self.compile(rows)
        b = self.compile(rows[::-1])
        self.assertEqual(a[:2], b[:2])

    def test_invalid_and_duplicate_rows(self):
        for rows in [["bad\n"], ["1\teng\twe go.\t2020\n"] * 2,
                     ["1\teng\twe go.\t2020\n"], ["1\tfra\tbonjour.\t2020\n"]]:
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                self.compile(rows)

    def test_wrong_hash_rejected(self):
        self.path.write_text("1\teng\twe go.\t2020\n", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "SHA256 mismatch"):
            compile_counts(self.path, "0" * 64)


if __name__ == "__main__":
    unittest.main()
