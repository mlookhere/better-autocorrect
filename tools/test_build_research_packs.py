import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from build_research_packs import build
from compile_language_pack import digest

class BuildTests(unittest.TestCase):
    def fixture(self, directory):
        manifest = {"sources": []}
        reports = []
        for name in ["aosp-en", "aosp-en-us", "symspell-unigram"]:
            source = {"id":name, "role":"keyboard" if name.startswith("aosp") else "frequency", "blob":name}
            manifest["sources"].append(source)
            raw = (b'{"kind":"word","surface":"hello","key":"hello","count":100}\n' if name == "symspell-unigram" else b'{"kind":"word","surface":"hello","key":"hello","score":100,"eligible":true,"attributes":{"word":"hello","f":"100"}}\n')
            (directory / f"{name}.jsonl").write_bytes(raw)
            (directory / f"{name}.notice.txt").write_bytes(b"notice")
            reports.append({"id":name,"source":source,"git_blob":name,"sha256":"raw",
                            "notice_sha256":digest(b"notice"),"counts":{"word":1}})
        (directory / "report.json").write_text(json.dumps({"sources":reports,"errors":[]}))
        return manifest

    def test_reject_tampered_notice_and_missing_source(self):
        with tempfile.TemporaryDirectory() as root:
            directory = Path(root)
            manifest = self.fixture(directory)
            (directory / "aosp-en.notice.txt").write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "notice mismatch"):
                build(directory, manifest, directory / "out")
            manifest["sources"].pop()
            with self.assertRaisesRegex(ValueError, "incomplete"):
                build(directory, manifest, directory / "out2")

    def test_reject_insufficient_real_pack(self):
        with tempfile.TemporaryDirectory() as root:
            directory = Path(root)
            manifest = self.fixture(directory)
            with self.assertRaisesRegex(ValueError, "insufficient"):
                build(directory, manifest, directory / "out")

    def test_inventory_separates_roles_and_packs(self):
        with tempfile.TemporaryDirectory() as root:
            directory = Path(root)
            manifest = self.fixture(directory)
            with patch("build_research_packs.compile_pack", return_value=(b"pack", {"entries":10000})):
                summary = build(directory, manifest, directory / "out")
            self.assertEqual(len(summary["sources"]), 3)
            self.assertTrue(summary["research_only"])
            self.assertEqual(len(list((directory / "out").glob("*.tsv"))), 2)
            self.assertEqual(summary["sources"][-1]["compiled"]["entries"], 1)
            self.assertTrue((directory / "out" / "symspell-unigram.jsonl").exists())

if __name__ == "__main__":
    unittest.main()
