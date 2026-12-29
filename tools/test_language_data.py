import unittest
import io
from urllib.error import HTTPError
from unittest.mock import patch, call
from language_data import download
from language_data import git_blob, parse_aosp, parse_counts, parse_cmu, parse_wordlist, normalized

class LanguageDataTests(unittest.TestCase):
    def test_blob(self):
        self.assertEqual(git_blob(b""), "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391")

    def test_aosp_preserves_policy_and_children(self):
        rows = list(parse_aosp(["dictionary=en", " word=Hello,f=200",
                               " shortcut=hi,f=whitelist", " bigram=world,f=15",
                               "word=helo,f=20,not_a_word=true",
                               "word=other,f=1,possibly_offensive=true",
                               "word=new,f=50,unknown=true"]))
        self.assertEqual(rows[0]["key"], "hello")
        self.assertTrue(rows[0]["eligible"])
        self.assertEqual(rows[1]["parent"], "Hello")
        self.assertEqual(rows[2]["kind"], "bigram")
        self.assertFalse(any(row["eligible"] for row in rows[1:]))
        with self.assertRaises(ValueError):
            list(parse_aosp(["word=test,f=256"]))

    def test_aosp_real_metadata_and_fail_closed_flags(self):
        rows = list(parse_aosp(["word=hello,f=200,flags=,originalFreq=200",
                               "word=world,f=120,flags=offensive,originalFreq=120",
                               "word=test,f=120,flags=,originalFreq=bad",
                               "word=foo,f=whitelist",
                               "word=bar,f=120,flags=,future_field=1"]))
        self.assertTrue(rows[0]["eligible"])
        self.assertFalse(any(row["eligible"] for row in rows[1:]))

    def test_counts_not_spelling_authority(self):
        row = next(parse_counts(["hello world 123"], 2))
        self.assertEqual(row["count"], 123)
        self.assertFalse(row["eligible"])
        with self.assertRaises(ValueError):
            list(parse_counts(["word -1"], 1))

    def test_wordlist_preserves_case(self):
        rows = list(parse_wordlist(["Hello", "don't", "colour", ""]))
        self.assertEqual(rows[0]["surface"], "Hello")
        self.assertEqual(rows[0]["key"], "hello")
        self.assertFalse(any(row["eligible"] for row in rows))

    def test_pronunciation_variants(self):
        row = next(parse_cmu(["read(2) R EH1 D # comment"]))
        self.assertEqual(row["key"], "read")
        self.assertEqual(row["phones"], ["R", "EH1", "D"])
        self.assertEqual(normalized("DON’T"), "don't")

class DownloadRetryTests(unittest.TestCase):
    def test_transient_http_retry(self):
        with patch("language_data.urlopen", side_effect=[
            HTTPError("https://example.invalid", 503, "busy", {}, None),
            HTTPError("https://example.invalid", 429, "busy", {}, None),
            io.BytesIO(b"payload")
        ]) as opener, patch("language_data.sleep") as wait:
            self.assertEqual(download("https://example.invalid"), b"payload")
            self.assertEqual(opener.call_count, 3)
            self.assertEqual(wait.call_args_list, [call(2), call(4)])

    def test_exhaustion_and_permanent_error(self):
        for code, attempts in ((503, 5), (404, 1), (403, 1)):
            with self.subTest(code=code):
                with patch("language_data.urlopen", side_effect=[
                    HTTPError("https://example.invalid", code, "failure", {}, None)
                    for _ in range(attempts)
                ]) as opener, patch("language_data.sleep") as wait:
                    with self.assertRaises(HTTPError):
                        download("https://example.invalid")
                    self.assertEqual(opener.call_count, attempts)
                    self.assertEqual(wait.call_count, attempts - 1)

    def test_recovers_after_previous_retry_budget(self):
        failures = [HTTPError("https://example.invalid", 503, "busy", {}, None)
                    for _ in range(4)]
        with patch("language_data.urlopen", side_effect=failures + [io.BytesIO(b"payload")]) as opener, patch("language_data.sleep") as wait:
            self.assertEqual(download("https://example.invalid"), b"payload")
            self.assertEqual(opener.call_count, 5)
            self.assertEqual(wait.call_args_list, [call(2), call(4), call(8), call(16)])

    def test_invalid_data_never_retried(self):
        with patch("language_data.MAX_DOWNLOAD", 3), patch(
            "language_data.urlopen", return_value=io.BytesIO(b"abcd")
        ) as opener, patch("language_data.sleep") as wait:
            with self.assertRaises(ValueError):
                download("https://example.invalid")
            self.assertEqual(opener.call_count, 1)
            wait.assert_not_called()

if __name__ == "__main__":
    unittest.main()
