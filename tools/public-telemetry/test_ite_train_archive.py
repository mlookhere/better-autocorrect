"""Exercise train sampling through real labelled CSV tables in a synthetic ZIP."""
import contextlib
import csv
import hashlib
import io
import json
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
import unittest
from zipfile import ZIP_DEFLATED, ZipFile

from full_corpora import ite_report
import ite_layout
import ite_selected
from ite_train_sample import TrainSample


def participant(split):
    for number in range(100):
        value = f"synthetic-{number}"
        holdout = hashlib.sha256(f"ite-v1:{value}".encode()).digest()[0] < 51
        if holdout == (split == "holdout"):
            return value
    raise AssertionError("missing synthetic participant")


def table(archive, name, header, records):
    stream = io.StringIO(newline="")
    writer = csv.writer(stream)
    writer.writerow(header)
    writer.writerows(records)
    archive.writestr(name, stream.getvalue())


def fixture(ac, *, extra_sections=()):
    data = io.BytesIO()
    train, holdout = participant("train"), participant("holdout")
    with ZipFile(data, "w", compression=ZIP_DEFLATED) as archive:
        table(archive, "english/test_sections_labeled_en.csv",
              ["TEST SECTION ID", "PARTICIPANT ID"],
              [("a", train), ("b", train), ("c", holdout), ("d", holdout), *extra_sections])
        table(archive, "english/ac_words_en.csv",
              ["TEST_SECTION_ID", "TYPED_WORD", "AC_WORD", "ORIGINAL_WORD"], ac)
        table(archive, "english/pred_words_en.csv",
              ["TEST_SECTION_ID", "TYPED_WORD", "PRED_WORD", "ORIGINAL_WORD"],
              [("a", "predict", "prediction", "prediction"), ("c", "held", "held", "held")])
    data.seek(0)
    return data


def parse(data, sample):
    with ZipFile(data) as archive, contextlib.redirect_stdout(io.StringIO()):
        return ite_report(archive, observe=sample.observe)


class ArchiveSamplingTests(unittest.TestCase):
    def test_participant_split_and_filters(self):
        sample = TrainSample()
        report = parse(fixture([
            ("a", " TeH ", "the", "THE"), ("b", "teh", "the", "the"),
            ("a", "clean", "clean", "clean"), ("b", "abc", "a", "a"),
            ("c", "hidden", "hidden", "hidden"), ("d", "heldout", "heldout", "heldout"),
            ("a", "ab", "ab", "ab"), ("a", "two words", "two words", "two words"),
            ("b", "don't", "don't", "don't"), ("b", "x" * 33, "abc", "abc"),
            ("a", "abc", "x" * 33, "x" * 33), ("b", "abc123", "abc", "abc"),
            ("unmatched", "other", "other", "other"),
        ]), sample)
        self.assertEqual(sample.eligible, 4)
        self.assertEqual(sample.words(), [
            {"typed": "teh", "intended": "the"}, {"typed": "teh", "intended": "the"},
            {"typed": "clean", "intended": "clean"}, {"typed": "abc", "intended": "a"},
        ])
        self.assertEqual(report["tables"]["ac"]["unmatched_sections"], 1)
        self.assertEqual(report["tables"]["ac"]["splits"]["holdout"]["eligible"], 2)
        self.assertEqual(report["tables"]["pred"]["splits"]["train"]["eligible"], 1)

    def test_cap_matches_independent_ordinal_oracle(self):
        words = [f"abc{chr(97 + i // 676)}{chr(97 + i // 26 % 26)}{chr(97 + i % 26)}"
                 for i in range(5000)]
        selected = sorted(sorted(range(len(words)), key=lambda i: (
            hashlib.sha256(f"ite-train-retrieval-v1:{i}".encode()).digest(), i))[:4096])
        events = [("a" if i % 2 else "b", word, word, word) for i, word in enumerate(words)]
        # Interleave excluded rows so only eligible train ordinals determine priority.
        mixed = [row for event in events for row in [("c", "held", "held", "held"), event]]
        sample = TrainSample()
        parse(fixture(mixed), sample)
        self.assertEqual(sample.eligible, 5000)
        self.assertEqual(sample.words(), [{"typed": words[i], "intended": words[i]} for i in selected])

    def test_duplicate_section_rejected(self):
        with self.assertRaisesRegex(ValueError, "invalid section grouping"):
            parse(fixture([("a", "abc", "abc", "abc"), ("c", "abc", "abc", "abc")],
                          extra_sections=[("a", participant("holdout"))]), TrainSample())


class RangeArchiveExportTests(unittest.TestCase):
    def test_real_reader_and_export_cli(self):
        data = fixture([
            ("a", "teh", "the", "the"), ("b", "teh", "the", "the"),
            ("a", "clean", "clean", "clean"), ("c", "fro", "for", "for"),
        ]).getvalue()
        requests = []

        def fetch(request, timeout):
            match = re.fullmatch(r"bytes=(\d+)-(\d+)", request.get_header("Range"))
            self.assertIsNotNone(match)
            start, end = map(int, match.groups())
            self.assertTrue(0 <= start <= end < len(data))
            requests.append((start, end))
            response = io.BytesIO(data[start:end + 1])
            response.status = 206
            response.headers = {"Content-Range": f"bytes {start}-{end}/{len(data)}"}
            return response

        with TemporaryDirectory() as directory:
            root = Path(directory)
            report, train, holdout = (root / name for name in ("report.json", "train.jsonl", "holdout.jsonl"))
            argv = ["ite_selected.py", "--output", str(report), "--train-sample", str(train),
                    "--benchmark", str(holdout)]
            with patch.object(ite_layout, "SIZE", len(data)), patch.object(ite_selected, "SIZE", len(data)), \
                    patch.object(ite_selected.SelectedReader, "BLOCK", 128), \
                    patch.object(ite_layout, "urlopen", side_effect=fetch), \
                    patch.object(sys, "argv", argv), contextlib.redirect_stdout(io.StringIO()) as stdout:
                ite_selected.main()
            self.assertGreater(len(requests), 1)
            self.assertEqual([json.loads(line) for line in train.read_text().splitlines()], [
                {"typed": "teh", "intended": "the"}, {"typed": "teh", "intended": "the"},
                {"typed": "clean", "intended": "clean"}])
            self.assertEqual([json.loads(line) for line in holdout.read_text().splitlines()], [
                {"typed": "fro", "intended": "for", "commercialCorrect": True,
                 "category": "transposition"}])
            aggregate = json.loads(report.read_text())
            self.assertEqual(aggregate["train_single_token_sample_cases"], 3)
            self.assertEqual(aggregate["heldout_single_token_benchmark_cases"], 1)
            self.assertEqual(aggregate["transferred_bytes"], sum(end - start + 1 for start, end in requests))
            self.assertEqual(aggregate["requested_range_bytes"], aggregate["transferred_bytes"])
            self.assertTrue(aggregate["member_crc_verified"])
            self.assertFalse(aggregate["full_archive_checksum_verified_this_run"])
            for word in ("teh", "the", "clean", "fro", "for", "predict", "prediction"):
                self.assertNotIn(json.dumps(word), stdout.getvalue())
                self.assertNotIn(json.dumps(word), report.read_text())


if __name__ == "__main__":
    unittest.main()
