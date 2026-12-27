"""Isolated CLI wiring tests using synthetic callback events; no network."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import re
import sys
import tempfile
import types
import unittest
from unittest.mock import patch


EVENTS = [
    ('ac', 'train', 'teh', 'the', 'the'),
    ('ac', 'holdout', 'fro', 'for', 'for'),
    ('pred', 'train', 'prediction', 'predicted', 'predicted'),
    ('ac', 'train', 'clean', 'clean', 'clean'),
]


class Reader:
    network_bytes = 12
    requested = 12


class ExportTests(unittest.TestCase):
    def setUp(self):
        layout = types.SimpleNamespace(DirectoryReader=Reader, SIZE=100, RangeUnavailable=ValueError)
        corpora = types.SimpleNamespace(ite_report=self.report, WORD=re.compile(r'[a-z]+'), kind=lambda *_: 'synthetic')
        spec = importlib.util.spec_from_file_location('isolated_ite_selected', Path(__file__).with_name('ite_selected.py'))
        self.module = importlib.util.module_from_spec(spec)
        with patch.dict(sys.modules, {'ite_layout': layout, 'full_corpora': corpora}):
            spec.loader.exec_module(self.module)
        self.module.ZipFile = lambda _: contextlib.nullcontext(None)
        self.module.SelectedReader = Reader
        self.events = EVENTS
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def report(self, archive, observe=None):
        if observe:
            for event in self.events:
                observe(*event)
        return {'synthetic': True}

    def run_cli(self, *args):
        with patch.object(sys, 'argv', ['ite_selected.py', *map(str, args)]), contextlib.redirect_stdout(io.StringIO()) as stdout:
            self.module.main()
        return stdout.getvalue()

    def test_both_exports_and_legacy_parity(self):
        report, holdout, train = (self.root / name for name in ('report', 'holdout', 'train'))
        self.run_cli('--output', report, '--benchmark', holdout)
        legacy = holdout.read_bytes()
        legacy_report = json.loads(report.read_text())
        holdout.unlink()
        stdout = self.run_cli('--output', report, '--benchmark', holdout, '--train-sample', train)
        self.assertEqual(holdout.read_bytes(), legacy)
        self.assertEqual([json.loads(line) for line in train.read_text().splitlines()], [
            {'typed': 'teh', 'intended': 'the'}, {'typed': 'clean', 'intended': 'clean'}])
        current = json.loads(report.read_text())
        self.assertEqual(current.pop('train_single_token_eligible'), 2)
        self.assertEqual(current.pop('train_single_token_sample_cases'), 2)
        self.assertEqual(current.pop('train_single_token_sample_limit'), 4096)
        self.assertEqual(current, legacy_report)
        for word in ('teh', 'clean', 'fro', 'prediction'):
            self.assertNotIn('"'+word+'"', stdout)

    def test_train_only_and_empty(self):
        report, train = self.root/'report', self.root/'train'
        self.run_cli('--output', report, '--train-sample', train)
        self.assertEqual(json.loads(report.read_text())['train_single_token_sample_cases'], 2)
        train.unlink()
        self.events = [EVENTS[1]]
        with self.assertRaisesRegex(ValueError, 'empty training sample'):
            self.run_cli('--output', report, '--train-sample', train)
        self.assertFalse(train.exists())

    def test_cleanup_on_report_failure(self):
        train = self.root/'train'
        with self.assertRaises(IsADirectoryError):
            self.run_cli('--output', self.root, '--train-sample', train)
        self.assertFalse(train.exists())

    def test_preserve_existing_and_reject_collisions(self):
        report, train = self.root/'report', self.root/'train'
        train.write_text('preserve')
        with self.assertRaises(FileExistsError):
            self.run_cli('--output', report, '--train-sample', train)
        self.assertEqual(train.read_text(), 'preserve')
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            self.run_cli('--output', train, '--train-sample', train)
        self.assertEqual(train.read_text(), 'preserve')

    def test_cleanup_both_on_report_failure(self):
        train, holdout = self.root/'train', self.root/'holdout'
        with self.assertRaises(IsADirectoryError):
            self.run_cli('--output', self.root, '--benchmark', holdout, '--train-sample', train)
        self.assertFalse(train.exists())
        self.assertFalse(holdout.exists())

    def test_cleanup_partial_holdout_on_parser_failure(self):
        report, train, holdout = self.root/'report', self.root/'train', self.root/'holdout'
        def fail(archive, observe):
            observe(*EVENTS[1])
            raise ValueError('synthetic parser failure')
        with patch.object(self.module, 'ite_report', fail), self.assertRaisesRegex(ValueError, 'synthetic parser failure'):
            self.run_cli('--output', report, '--benchmark', holdout, '--train-sample', train)
        self.assertFalse(holdout.exists())
        self.assertFalse(train.exists())

    def test_existing_holdout_preserved(self):
        report, holdout = self.root/'report', self.root/'holdout'
        holdout.write_text('preserve')
        with self.assertRaises(FileExistsError):
            self.run_cli('--output', report, '--benchmark', holdout)
        self.assertEqual(holdout.read_text(), 'preserve')

    def test_existing_train_preserved_and_new_holdout_removed(self):
        report, train, holdout = self.root/'report', self.root/'train', self.root/'holdout'
        train.write_text('preserve')
        with self.assertRaises(FileExistsError):
            self.run_cli('--output', report, '--benchmark', holdout, '--train-sample', train)
        self.assertEqual(train.read_text(), 'preserve')
        self.assertFalse(holdout.exists())


if __name__ == '__main__':
    unittest.main()
