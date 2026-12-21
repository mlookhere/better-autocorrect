import json
import unittest
from unittest.mock import patch
from urllib.error import URLError
from osf_components import API, ROOT, inventory

def node(guid, public=True):
    return {"id": guid, "type": "nodes", "attributes": {"public": public},
            "relationships": {"license": {"data": {"id": "a"*24}}}}

def responses(guid, children=(), files=(), providers=("osfstorage",)):
    url = API + guid + "/"
    return {
        url: {"data": node(guid)},
        url+"children/": {"data": [node(c) for c in children]},
        url+"files/": {"data": [{"attributes":{"name":p}} for p in providers]},
        url+"files/osfstorage/": {"data": [{"attributes":f} for f in files]}
    }

def run(data):
    calls = []
    def get(url, limit):
        calls.append(url)
        return json.dumps(data[url]).encode()
    return inventory(get), calls

class ComponentTests(unittest.TestCase):
    def test_empty_root_with_child_archive(self):
        data = responses(ROOT, children=["abcde"])
        data.update(responses("abcde", files=[{"kind":"file","name":"private-example.zip",
            "size":123,"extra":{"hashes":{"sha256":"hidden"}}}]))
        report,calls = run(data)
        self.assertEqual(len(calls),8)
        self.assertEqual(report["status"],"metadata-observed-review-required")
        self.assertEqual(report["nodes"][1]["archives_with_hash_metadata"],1)
        self.assertEqual(report["nodes"][1]["archives_with_size"],1)
        self.assertFalse(report["eligible"])
        self.assertFalse(report["archive_downloaded"])
        self.assertNotIn("private-example",json.dumps(report))
        self.assertNotIn("hidden",json.dumps(report))

    def test_bounds_and_external_provider_are_explicit(self):
        data = responses(ROOT, children=["abcde"], files=[{"kind":"folder"}],
                         providers=["osfstorage","github","unknown-private"])
        with patch("osf_components.MAX_NODES",1):
            report,calls = run(data)
        self.assertEqual(len(calls),4)
        self.assertTrue(report["truncated"])
        self.assertEqual(report["status"],"metadata-partial-review-required")
        self.assertEqual(report["nodes"][0]["providers"],{"osfstorage":1,"github":1,"other":1})

    def test_invalid_identity_and_unavailable_fail_closed(self):
        data = responses(ROOT)
        data[API+ROOT+"/"]["data"] = node("abcde")
        report,calls = run(data)
        self.assertEqual(report["status"],"metadata-invalid-or-unexpected")
        self.assertEqual(len(calls),1)
        def unavailable(*args):
            raise URLError("private")
        report = inventory(unavailable)
        self.assertEqual(report["status"],"metadata-unavailable")
        self.assertFalse(report["eligible"])
        self.assertNotIn("private",json.dumps(report))

    def test_private_child_is_not_followed(self):
        data = responses(ROOT)
        data[API+ROOT+"/children/"]["data"] = [node("abcde",False)]
        report,calls = run(data)
        self.assertEqual(report["status"],"metadata-invalid-or-unexpected")
        self.assertEqual(len(calls),4)
        self.assertFalse(report["eligible"])
