import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from verify_bundled_english import verify


class BundledEnglishTests(unittest.TestCase):
    def test_exact_inventory_and_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            file = root / "fiction" / "words.tsv"
            file.parent.mkdir()
            data = b"the\t123\n"
            file.write_bytes(data)
            digest = hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
            with patch("verify_bundled_english.ASSETS", {"fiction/words.tsv": digest}):
                self.assertEqual(verify(root), len(data))
                file.write_bytes(b"the\t124\n")
                with self.assertRaisesRegex(ValueError, "digest mismatch"):
                    verify(root)
                file.write_bytes(data)
                (root / "extra.txt").touch()
                with self.assertRaisesRegex(ValueError, "inventory mismatch"):
                    verify(root)
                (root / "extra.txt").unlink()
                file.unlink()
                with self.assertRaisesRegex(ValueError, "inventory mismatch"):
                    verify(root)

    def test_symlink_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "link").symlink_to(root / "absent")
            with self.assertRaisesRegex(ValueError, "linked resource"):
                verify(root)


if __name__ == "__main__":
    unittest.main()
