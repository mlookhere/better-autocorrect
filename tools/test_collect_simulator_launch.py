import pathlib
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from collect_simulator_launch import collect


class CollectorTests(unittest.TestCase):
    def test_installed_extension(self):
        with tempfile.TemporaryDirectory() as root:
            base = pathlib.Path(root)
            ext = base / 'app' / 'PlugIns' / 'BetterKeyboard.appex'
            ext.mkdir(parents=True)
            info = {'CFBundleIdentifier': 'com.mlookhere.betterautocorrect.keyboard', 'CFBundleExecutable': 'BetterKeyboard', 'CFBundleVersion': '11', 'NSExtension': {}}
            (ext / 'Info.plist').write_bytes(plistlib.dumps(info))
            (ext / 'BetterKeyboard.debug.dylib').touch()
            def command(args, **kwargs):
                return subprocess.CompletedProcess(args, 0, str(base / 'app') if 'get_app_container' in args else 'evidence', '')
            with patch('collect_simulator_launch.subprocess.run', side_effect=command) as mock:
                collect('test-udid', base / 'report')
            self.assertEqual(mock.call_count, 5)
            self.assertEqual(plistlib.loads((base / 'report' / 'extension.plist').read_bytes()), info)
            self.assertTrue((base / 'report' / 'debug-dependencies.txt').is_file())
            self.assertIn('com.mlookhere.betterautocorrect.keyboard', (mock.call_args_list[0].args[0][-1]))

    def test_unavailable_simulator(self):
        with tempfile.TemporaryDirectory() as root:
            out = pathlib.Path(root)
            with patch('collect_simulator_launch.subprocess.run', side_effect=FileNotFoundError('xcrun')):
                collect('test-udid', out)
            self.assertIn('unavailable', (out / 'launch.log').read_text())
            self.assertIn('unavailable', (out / 'app-container.txt').read_text())

    def test_timeout_then_missing_app(self):
        with tempfile.TemporaryDirectory() as root:
            out = pathlib.Path(root)
            with patch('collect_simulator_launch.subprocess.run', side_effect=[subprocess.TimeoutExpired('log', 60), subprocess.CompletedProcess([], 1, '', 'not installed')]):
                collect('test-udid', out)
            self.assertIn('unavailable', (out / 'launch.log').read_text())
            self.assertIn('not installed', (out / 'app-container.txt').read_text())

    def test_missing_extension(self):
        with tempfile.TemporaryDirectory() as root:
            out = pathlib.Path(root) / 'report'
            with patch('collect_simulator_launch.subprocess.run', return_value=subprocess.CompletedProcess([], 0, root, '')):
                collect('test-udid', out)
            self.assertTrue((out / 'extension-error.txt').is_file())

if __name__ == '__main__':
    unittest.main()
