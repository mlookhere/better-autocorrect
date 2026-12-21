import json
import unittest
from compile_language_pack import compile_pack, digest, HEADER

def row(word, score=100, **extra):
    return {"kind":"word", "surface":word, "key":word.lower(), "score":score,
            "eligible":True, "attributes":{"word":word, "f":str(score), **extra}}

def encode(rows):
    return "\n".join(json.dumps(r) for r in rows).encode()

class CompilerTests(unittest.TestCase):
    def compile(self, rows):
        raw = encode(rows)
        return compile_pack(raw, "aosp-en-us", digest(raw))

    def test_deterministic_pack_and_duplicates(self):
        rows = [row("world", 40), row("hello", 90), row("world", 60)]
        output, report = self.compile(rows)
        self.assertEqual(output, (HEADER + "hello\t90\nworld\t60\n").encode())
        self.assertEqual(self.compile(list(reversed(rows)))[0], output)
        self.assertEqual(report["entries"], 2)
        self.assertEqual(report["pack_sha256"], digest(output))
        self.assertTrue(report["research_only"])

    def test_quarantine_conflicting_and_unsupported_forms(self):
        output, report = self.compile([row("hello"), row("world"), row("world", flags="x"),
            row("Name"), row("don't"), row("bad", possibly_offensive="true"), row("future", unknown="1"),
            row("empty", 0), {"kind":"shortcut"}])
        self.assertEqual(output, (HEADER + "hello\t100\n").encode())
        self.assertEqual(report["excluded"]["quarantined"], 4)
        self.assertEqual(report["excluded"]["case_or_unsupported"], 2)

    def test_reject_integrity_mismatch_and_empty(self):
        raw = encode([row("hello")])
        with self.assertRaises(ValueError):
            compile_pack(raw, "aosp-en-us", "0" * 64)
        with self.assertRaises(ValueError):
            compile_pack(raw, "unapproved", digest(raw))
        with self.assertRaises(ValueError):
            self.compile([row("Name")])

    def test_reject_malformed_records(self):
        with self.assertRaises(ValueError):
            self.compile([{"kind":"word"}])
        with self.assertRaises(ValueError):
            self.compile([{"kind":"unknown"}])

if __name__ == "__main__":
    unittest.main()
