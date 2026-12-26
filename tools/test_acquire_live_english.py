import bz2
import hashlib
import io
from pathlib import Path
import tempfile
import unittest

from acquire_live_english import copy_bounded, unpack


class AcquireEnglishTests(unittest.TestCase):
    def test_bounded_copy(self):
        output = io.BytesIO()
        self.assertEqual(copy_bounded(io.BytesIO(b"abc"), output, 3),
                         (hashlib.sha256(b"abc").hexdigest(), 3))
        self.assertEqual(output.getvalue(), b"abc")
        for data, limit in [(b"", 3), (b"abcd", 3)]:
            with self.assertRaises(ValueError):
                copy_bounded(io.BytesIO(data), io.BytesIO(), limit)

    def test_unpack_exact_hash_and_discovery(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            raw = b"1\teng\twe go.\t2026-12-26\n"
            archive = root / "input.bz2"
            archive.write_bytes(bz2.compress(raw))
            expected = hashlib.sha256(archive.read_bytes()).hexdigest()
            for name, pin in [("pinned.tsv", expected), ("discovered.tsv", None)]:
                target = root / name
                self.assertEqual(unpack(archive, target, pin),
                                 (expected, hashlib.sha256(raw).hexdigest(), len(raw)))
                self.assertEqual(target.read_bytes(), raw)
            with self.assertRaisesRegex(ValueError, "archive SHA256 mismatch"):
                unpack(archive, root / "rejected.tsv", "0" * 64)
            self.assertFalse((root / "rejected.tsv").exists())

    def test_corrupt_archive_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "invalid.bz2"
            archive.write_bytes(b"not bzip2")
            with self.assertRaises(OSError):
                unpack(archive, root / "output.tsv", None)


if __name__ == "__main__":
    unittest.main()
