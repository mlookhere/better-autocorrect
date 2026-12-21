import json
import unittest
from compile_auxiliary_pack import compile_auxiliary

def raw(*rows):
    return "\n".join(json.dumps(r) for r in rows).encode()

class AuxiliaryTests(unittest.TestCase):
    def test_frequency_keeps_source_counts_and_is_deterministic(self):
        a = {"kind":"word","key":"hello","surface":"hello","count":42}
        b = {"kind":"word","key":"world","surface":"world","count":12}
        source = {"id":"freq","role":"frequency"}
        output, report = compile_auxiliary(raw(a,b,a), source)
        self.assertEqual(output, compile_auxiliary(raw(b,a),source)[0])
        self.assertEqual(report["entries"],2)
        self.assertEqual(report["records"],3)
    def test_spelling_preserves_case_and_locale(self):
        row = {"kind":"word","key":"alex","surface":"Alex","valid_surface":True}
        output, _ = compile_auxiliary(raw(row),{"id":"gb","role":"spelling","locale":"en_GB"})
        self.assertEqual(json.loads(output.splitlines()[1]),["alex","Alex",True])
    def test_invalid_count_and_phone_rejected(self):
        with self.assertRaises(ValueError):
            compile_auxiliary(raw({"kind":"word","key":"a","surface":"a","count":-1}),{"id":"freq","role":"frequency"})
        with self.assertRaises(ValueError):
            compile_auxiliary(raw({"kind":"pronunciation","key":"a","surface":"a","variant":"a","phones":["???"]}),{"id":"cmu","role":"phonetics"})
    def test_bigram_and_pronunciation(self):
        out,_ = compile_auxiliary(raw({"kind":"bigram","key":"hello world","surface":"hello world","count":5}),{"id":"ctx","role":"context"})
        self.assertEqual(json.loads(out.splitlines()[1]),["hello world","hello world",5])
        out,_ = compile_auxiliary(raw({"kind":"pronunciation","key":"read","surface":"read","variant":"read(2)","phones":["R","EH1","D"]}),{"id":"cmu","role":"phonetics"})
        self.assertEqual(json.loads(out.splitlines()[1])[-1],"R EH1 D")
