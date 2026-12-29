import io
import unittest
from unittest.mock import call, patch
from urllib.error import HTTPError, URLError
from zipfile import ZipFile
from acquire import fetch, segments, summarize_text, members

class AcquisitionTests(unittest.TestCase):
    def test_transient_fetch_retry(self):
        for error in (TimeoutError("read timed out"), URLError(TimeoutError()), HTTPError("https://example.test",503,"unavailable",{},None)):
            with self.subTest(error=type(error).__name__), patch("acquire.urlopen",side_effect=[error,io.BytesIO(b"ok")]) as request, patch("acquire.sleep") as pause:
                self.assertEqual(fetch("https://example.test",2),b"ok")
                self.assertEqual(request.call_count,2)
                pause.assert_called_once_with(1)

    def test_fetch_retry_exhaustion_and_nontransient_fail_closed(self):
        with patch("acquire.urlopen",side_effect=TimeoutError("read timed out")) as request, patch("acquire.sleep") as pause:
            with self.assertRaises(TimeoutError): fetch("https://example.test",2)
            self.assertEqual(request.call_count,3)
            self.assertEqual(pause.call_args_list,[call(1),call(2)])
        with patch("acquire.urlopen",side_effect=HTTPError("https://example.test",404,"missing",{},None)) as request, patch("acquire.sleep") as pause:
            with self.assertRaises(HTTPError): fetch("https://example.test",2)
            request.assert_called_once()
            pause.assert_not_called()
        with patch("acquire.urlopen",return_value=io.BytesIO(b"too long")) as request, patch("acquire.sleep") as pause:
            with self.assertRaisesRegex(ValueError,"download exceeds bound"): fetch("https://example.test",2)
            request.assert_called_once()
            pause.assert_not_called()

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
