import unittest
from unittest.mock import patch

import compile_esdb_candidate as candidate
from language_data import git_blob

class CandidateTests(unittest.TestCase):
    def test_deterministic_filter_and_counts(self):
        raw = "zebra\ncat\ncat\nCat\nNew York\ncan't\nnaïve\nab\n dog\n".encode()
        pack, counts = candidate.compile_words(raw)
        self.assertEqual(pack, candidate.HEADER + b"cat\nzebra\n")
        self.assertEqual(counts, {"entries": 2, "bytes": len(pack),
                                  "source_rows": 9, "duplicates": 1, "unsupported": 6})
        self.assertEqual(candidate.compile_words(raw), (pack, counts))

    def test_reject_empty_malformed_and_oversized(self):
        for raw in (b"", b"ABC\n", b"cat\x00\n", b"cat\t\n", b"\xff"):
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                candidate.compile_words(raw)
        with patch.object(candidate, "MAX_RAW", 3), self.assertRaises(ValueError):
            candidate.compile_words(b"cat\n")
        with patch.object(candidate, "MAX_WORDS", 1), self.assertRaises(ValueError):
            candidate.compile_words(b"cat\ndog\n")
        with patch.object(candidate, "MAX_OUTPUT", len(candidate.HEADER)), self.assertRaises(ValueError):
            candidate.compile_words(b"cat\n")

    def test_notice_and_source_pins_fail_closed(self):
        raw, notice = b"cat\n", b"synthetic notice"
        with patch.multiple(candidate, SOURCE_BLOB=git_blob(raw),
                            NOTICE_SHA256=candidate.sha256(notice)):
            candidate.verify(raw, notice)
            for source, terms in ((raw + b"dog\n", notice), (raw, notice + b"!"), (raw, b"")):
                with self.subTest(source=source, terms=terms), self.assertRaises(ValueError):
                    candidate.verify(source, terms)
            with self.assertRaisesRegex(ValueError, "coverage smoke floor"):
                candidate.build(raw, notice)

    def test_real_build_report_has_no_automatic_authorization(self):
        words = ["z" + "".join(chr(97 + (n // p) % 26) for p in (676, 26, 1))
                 for n in range(10_000)]
        raw, notice = ("\n".join(words) + "\n").encode(), b"synthetic notice"
        with patch.multiple(candidate, SOURCE_BLOB=git_blob(raw),
                            NOTICE_SHA256=candidate.sha256(notice)):
            pack, report = candidate.build(raw, notice)
            self.assertEqual(report["status"], "candidate-only")
            self.assertEqual(report["role"], "exact-token-protection")
            self.assertEqual(report["entries"], 10_000)
            self.assertEqual(report["candidate_sha256"], candidate.sha256(pack))
            self.assertEqual(report["notice_sha256"], candidate.sha256(notice))
            self.assertEqual(candidate.build(raw, notice), (pack, report))
