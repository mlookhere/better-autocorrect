import stat
import plistlib
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile, ZipInfo

from package_unsigned_ipa import REQUIRED, package


class PackageTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.source = Path(self.temp.name) / "app.zip"
        self.output = Path(self.temp.name) / "app.ipa"

    def archive(self, extra=None, missing=None, keyboard_overrides=None):
        with ZipFile(self.source, "w") as archive:
            for name in sorted(REQUIRED - {missing}):
                entry = ZipInfo(name)
                entry.create_system = 3
                entry.external_attr = (stat.S_IFREG | 0o755) << 16
                if name.endswith("/Info.plist"):
                    metadata = {"CFBundleShortVersionString": "0.1.6", "CFBundleVersion": "8"}
                    if "/PlugIns/" in name:
                        metadata.update(keyboard_overrides or {})
                    archive.writestr(entry, plistlib.dumps(metadata))
                else:
                    archive.writestr(entry, name.encode())
            if extra:
                entry = ZipInfo(extra[0])
                entry.create_system = 3
                entry.external_attr = extra[1] << 16
                archive.writestr(entry, b"unexpected")

    def test_preserves_bytes_and_modes(self):
        self.archive()
        package(self.source, self.output)
        with ZipFile(self.source) as source, ZipFile(self.output) as ipa:
            self.assertEqual(set(ipa.namelist()), {"Payload/" + name for name in REQUIRED})
            for entry in source.infolist():
                target = ipa.getinfo("Payload/" + entry.filename)
                self.assertEqual(target.external_attr, entry.external_attr)
                self.assertEqual(ipa.read(target), source.read(entry))

    def test_rejects_missing_and_unsafe_entries(self):
        self.archive(missing=next(iter(REQUIRED)))
        with self.assertRaises(ValueError):
            package(self.source, self.output)
        for name, mode in [("BetterAutocorrect.app/../escape", stat.S_IFREG),
                           ("other/file", stat.S_IFREG),
                           ("BetterAutocorrect.app/link", stat.S_IFLNK)]:
            with self.subTest(name=name):
                self.archive(extra=(name, mode | 0o755))
                with self.assertRaises(ValueError):
                    package(self.source, self.output)
        self.assertFalse(self.output.exists())

    def test_rejects_mismatched_bundle_versions(self):
        for overrides in ({"CFBundleShortVersionString": "0.1.5"},
                          {"CFBundleVersion": "7"}, {"CFBundleVersion": ""}):
            with self.subTest(overrides=overrides):
                self.archive(keyboard_overrides=overrides)
                with self.assertRaisesRegex(ValueError, "mismatched CFBundle"):
                    package(self.source, self.output)
                self.assertFalse(self.output.exists())

    def test_does_not_overwrite(self):
        self.archive()
        self.output.write_bytes(b"existing")
        with self.assertRaises(FileExistsError):
            package(self.source, self.output)
        self.assertEqual(self.output.read_bytes(), b"existing")


if __name__ == "__main__":
    unittest.main()
