#!/usr/bin/env python3
"""Check that the Android integration harness cannot contaminate releases."""
import os
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch

from prepare_phase7_android_test import ROOT, prepare, DEV_MARKER, INTEGRATION


class OverlayTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for name in ('pubspec.yaml', 'pubspec.lock'):
            shutil.copyfile(ROOT / name, self.root / name)
        shutil.copytree(
            ROOT / 'tool/phase7_android_test',
            self.root / 'tool/phase7_android_test',
        )

    def test_production_check_is_read_only(self):
        before = (self.root / 'pubspec.lock').read_bytes()
        prepare(self.root, True)
        self.assertEqual((self.root / 'pubspec.lock').read_bytes(), before)
        self.assertFalse((self.root / 'integration_test').exists())

    def test_non_debug_materialization_is_denied(self):
        with patch.dict(os.environ, {'GITHUB_ACTIONS': 'true',
                                     'GYMLOG_ANDROID_SIGNING': 'persistent'}):
            with self.assertRaisesRegex(ValueError, 'disposable debug CI'):
                prepare(self.root, False)

    def test_exact_debug_overlay_and_release_rejection(self):
        with patch.dict(os.environ, {'GITHUB_ACTIONS': 'true',
                                     'GYMLOG_ANDROID_SIGNING': 'debug'}):
            prepare(self.root, False)
        fixture = self.root / 'tool/phase7_android_test'
        self.assertEqual((self.root / 'pubspec.lock').read_bytes(),
                         (fixture / 'pubspec.integration.lock').read_bytes())
        self.assertEqual(
            (self.root / 'integration_test/phase7_android_test.dart').read_bytes(),
            (fixture / 'phase7_android_test.dart.fixture').read_bytes(),
        )
        self.assertEqual(
            (self.root / 'pubspec.yaml').read_text(),
            (ROOT / 'pubspec.yaml').read_text().replace(
                DEV_MARKER, DEV_MARKER + INTEGRATION, 1),
        )
        with self.assertRaisesRegex(ValueError, 'Production pubspec'):
            prepare(self.root, True)

    def test_lock_drift_refused(self):
        with (self.root / 'pubspec.lock').open('a') as handle:
            handle.write('\n# drift\n')
        with self.assertRaisesRegex(ValueError, 'no longer matches'):
            prepare(self.root, True)


if __name__ == '__main__':
    unittest.main()
