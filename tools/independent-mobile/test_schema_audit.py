import io
import json
import unittest
from zipfile import ZipFile
from schema_audit import schema, audit

class SchemaAuditTests(unittest.TestCase):
    def test_allowlisted_header_only(self):
        profile = schema(b"participant_id,target_text,typed_text,private_name\nsecret,hello,helo,secret_value\n", False)
        self.assertEqual(profile["status"], "candidate-header")
        self.assertEqual(profile["recognized_fields"], ["participant_id", "target_text", "typed_text"])
        self.assertEqual(profile["unknown_columns"], 1)
        self.assertTrue(all(profile[k] for k in ("target_field_present", "input_or_event_field_present", "group_field_present")))
        self.assertNotIn("secret", json.dumps(profile))
        self.assertNotIn("private_name", json.dumps(profile))

    def test_headerless_and_unsupported(self):
        self.assertEqual(schema(b"hello,world\nfoo,bar\n", False)["status"], "no-recognized-header")
        self.assertEqual(schema(b"\xff", False)["status"], "unsupported-encoding")
        self.assertEqual(schema(b"", False)["status"], "empty-sample")

    def test_truncated_sample_discards_partial_line(self):
        result = schema(b"trial\tkey\ttarget\n1\ta\tcat\npartial", True)
        self.assertEqual(result["sampled_row_widths"], {3: 1})
        self.assertEqual(result["delimiter"], "tab")

    def test_archive_profiles_hide_filenames_and_rows(self):
        buffer = io.BytesIO()
        with ZipFile(buffer, "w") as archive:
            archive.writestr("private-participant.csv", "trial,key,target\n1,x,cat\n")
            archive.writestr("another-participant.csv", "trial,key,target\n2,y,dog\n")
            archive.writestr("private-video.mp4", b"not inspected")
        result = audit(buffer.getvalue())
        self.assertEqual(result["members"], 3)
        self.assertEqual(len(result["profiles"]), 2)
        self.assertEqual(sorted(p["members"] for p in result["profiles"]), [1, 2])
        encoded = json.dumps(result)
        for forbidden in ("private", "another", "cat", "dog"):
            self.assertNotIn(forbidden, encoded)
