import hashlib
import io
import json
import unittest
from unittest.mock import patch
from urllib.error import URLError
from zipfile import ZipFile

from noisy_archive import NODE, LICENSE, LICENSE_ID, DOWNLOAD, EXPECTED, inventory, probe

def make_archive(names=EXPECTED):
    buffer = io.BytesIO()
    with ZipFile(buffer, "w") as archive:
        for name in sorted(names):
            archive.writestr(name, "synthetic")
    return buffer.getvalue()

def responses(raw):
    return {
        NODE: json.dumps({"data":{"id":"5xwng","type":"nodes","attributes":{"public":True},
            "relationships":{"license":{"data":{"id":LICENSE_ID}}}}}).encode(),
        LICENSE: json.dumps({"data":{"id":LICENSE_ID,"type":"licenses",
            "attributes":{"url":"https://creativecommons.org/licenses/by/4.0/legalcode"}}}).encode(),
        DOWNLOAD: raw,
    }

def run(data):
    calls = []
    def get(url, limit):
        calls.append(url)
        return data[url]
    return probe(get), calls

class ArchiveTests(unittest.TestCase):
    def test_verified_archive_remains_quarantined(self):
        raw = make_archive()
        with patch("noisy_archive.OBSERVED_SHA256", hashlib.sha256(raw).hexdigest()):
            report, calls = run(responses(raw))
        self.assertEqual(calls, [NODE, LICENSE, DOWNLOAD])
        self.assertEqual(report["status"], "observed-archive-verified-review-required")
        self.assertTrue(report["archive_downloaded"])
        self.assertTrue(report["expected_members_present"])
        self.assertFalse(report["eligible"])
        self.assertFalse(report["publisher_checksum_verified"])
        self.assertNotIn("synthetic", json.dumps(report))

    def test_unverified_license_prevents_download(self):
        data = responses(make_archive())
        data[LICENSE] = b'{"data":{}}'
        report, calls = run(data)
        self.assertEqual(calls, [NODE, LICENSE])
        self.assertEqual(report["status"], "license-metadata-unverified")
        self.assertFalse(report["archive_downloaded"])

    def test_unavailable_does_not_qualify(self):
        data = responses(make_archive())
        def get(url, limit):
            if url == DOWNLOAD:
                raise URLError("unavailable")
            return data[url]
        report = probe(get)
        self.assertEqual(report["status"], "archive-unavailable")
        self.assertFalse(report["eligible"])
        self.assertFalse(report["archive_downloaded"])

    def test_wrong_hash_missing_member_and_bounds_fail(self):
        raw = make_archive()
        with self.assertRaises(ValueError):
            inventory(raw)
        missing = make_archive({"noisy_typing/json/keyboards.json"})
        with patch("noisy_archive.OBSERVED_SHA256", hashlib.sha256(missing).hexdigest()):
            with self.assertRaises(ValueError):
                inventory(missing)
        with patch("noisy_archive.MAX_ARCHIVE", 1):
            with self.assertRaises(ValueError):
                inventory(raw)
