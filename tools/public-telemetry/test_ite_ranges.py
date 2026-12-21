import unittest
from unittest.mock import MagicMock, patch
from urllib.error import URLError
from ite_layout import DirectoryReader, RangeUnavailable, SIZE
from ite_selected import SelectedReader

def response(start, size, data=None, status=206):
    result = MagicMock()
    result.__enter__.return_value = result
    result.status = status
    result.headers = {"Content-Range": f"bytes {start}-{start+size-1}/{SIZE}"}
    result.read.return_value = b"x"*size if data is None else data
    return result

class RangeRetryTests(unittest.TestCase):
    def test_timeout_retries_exact_range_and_charges_attempts(self):
        reader = DirectoryReader()
        reader.seek(10)
        with patch("ite_layout.urlopen", side_effect=[TimeoutError(), URLError(TimeoutError()), response(10, 3)]) as fetch:
            self.assertEqual(reader.read(3), b"xxx")
            self.assertEqual([call.args[0].get_header("Range") for call in fetch.call_args_list], ["bytes=10-12"]*3)
        self.assertEqual((reader.tell(), reader.transferred, reader.requested), (13, 3, 9))

    def test_body_timeout_discards_partial_and_retries(self):
        reader = DirectoryReader()
        broken = response(0, 3)
        broken.read.side_effect = TimeoutError()
        with patch("ite_layout.urlopen", side_effect=[broken, response(0, 3)]) as fetch:
            self.assertEqual(reader.read(3), b"xxx")
            self.assertEqual(fetch.call_count, 2)
        self.assertEqual((reader.tell(), reader.transferred, reader.requested), (3, 3, 6))

    def test_persistent_timeout_and_budget_fail_closed(self):
        reader = DirectoryReader()
        with patch("ite_layout.urlopen", side_effect=TimeoutError()) as fetch:
            with self.assertRaises(TimeoutError):
                reader.read(3)
            self.assertEqual(fetch.call_count, 3)
        self.assertEqual((reader.tell(), reader.transferred, reader.requested), (0, 0, 9))
        reader = DirectoryReader()
        reader.transfer_limit = 5
        with patch("ite_layout.urlopen", side_effect=TimeoutError()) as fetch:
            with self.assertRaises(RangeUnavailable):
                reader.read(3)
            self.assertEqual(fetch.call_count, 1)
        self.assertEqual(reader.requested, 3)

    def test_invalid_range_short_body_and_other_errors_are_not_retried(self):
        for error_or_response, expected in [(response(0, 3, status=200), RangeUnavailable),
                (response(0, 3, data=b"x"), RangeUnavailable), (URLError("other error"), URLError)]:
            with self.subTest(expected=expected):
                reader = DirectoryReader()
                with patch("ite_layout.urlopen", side_effect=[error_or_response]) as fetch:
                    with self.assertRaises(expected):
                        reader.read(3)
                    self.assertEqual(fetch.call_count, 1)
                self.assertEqual((reader.tell(), reader.transferred, reader.requested), (0, 0, 3))

    def test_selected_cache_shares_attempt_budget_across_blocks(self):
        reader = SelectedReader()
        reader.BLOCK = 4
        reader.transfer_limit = 12
        reader.seek(1)
        with patch("ite_layout.urlopen", side_effect=[TimeoutError(), response(0, 4), response(4, 4)]) as fetch:
            self.assertEqual(reader.read(5), b"xxxxx")
            self.assertEqual(reader.read(1), b"x")
            self.assertEqual(fetch.call_count, 3)
            reader.seek(9)
            with self.assertRaises(RangeUnavailable):
                reader.read(1)
        self.assertEqual(reader.tell(), 9)
        self.assertEqual((reader.network_bytes, reader.requested), (8, 12))
