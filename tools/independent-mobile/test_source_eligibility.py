import json
import unittest
from urllib.error import URLError
from source_eligibility import NODE, STORAGE, eligibility, probe

class EligibilityTests(unittest.TestCase):
    def registry(self):
        return {"sources": [
            {"id":"how-we-type-mobile-log","language":"fi","english_lexical_eligible":False},
            {"id":"noisy-typing-2023","language":"en","english_lexical_eligible":False,
             "metadata_url":NODE,"storage_url":STORAGE}]}

    def test_fail_closed_language_and_unreviewed_source(self):
        registry = self.registry()
        self.assertFalse(any(s["english_eligible"] for s in eligibility(registry).values()))
        for index in (0,1):
            registry = self.registry()
            registry["sources"][index]["english_lexical_eligible"] = True
            with self.assertRaises(ValueError):
                eligibility(registry)

    def test_metadata_only_aggregate(self):
        payloads = {NODE: {"data":{"id":"5xwng","type":"nodes","attributes":{"public":True},
                    "relationships":{"license":{"data":{"id":"example"}}}}},
                    STORAGE: {"data":[{"attributes":{"kind":"file","name":"private-name",
                    "size":123,"extra":{"hashes":{"sha256":"synthetic"}}}},
                    {"attributes":{"kind":"folder"}}],"links":{"next":"more"}}}
        calls = []
        def get(url, limit):
            calls.append(url)
            return json.dumps(payloads[url]).encode()
        result = probe(get)
        self.assertEqual(calls,[NODE,STORAGE])
        self.assertEqual(result["status"],"metadata-observed-review-required")
        self.assertTrue(result["license_relationship_present"])
        self.assertEqual(result["entry_kinds"],{"file":1,"folder":1})
        self.assertEqual(result["files_with_hash_metadata"],1)
        self.assertTrue(result["additional_pages"])
        self.assertFalse(result["eligible"])
        self.assertNotIn("private-name",json.dumps(result))

    def test_unavailable_and_unexpected_not_eligible(self):
        def unavailable(*args):
            raise URLError("private diagnostic")
        for get,status in [(unavailable,"metadata-unavailable"),
                           (lambda *args: b"{}", "metadata-invalid-or-unexpected")]:
            result = probe(get)
            self.assertEqual(result["status"],status)
            self.assertFalse(result["eligible"])
            self.assertFalse(result["archive_downloaded"])
            self.assertNotIn("private diagnostic",json.dumps(result))
