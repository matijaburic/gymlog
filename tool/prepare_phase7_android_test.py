#!/usr/bin/env python3
"""Materialize the integration-test-only SDK plugin on disposable CI checkout."""
import argparse
import os
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
ADDITIONS = {
    'flutter_driver', 'fuchsia_remote_debug_protocol', 'integration_test',
    'process', 'sync_http', 'webdriver',
}
DEV_MARKER = 'dev_dependencies:\n'
INTEGRATION = '  integration_test:\n    sdk: flutter\n'


def prepare(root: Path, check_only: bool) -> None:
    manifest = root / 'pubspec.yaml'
    lock = root / 'pubspec.lock'
    fixture_dir = root / 'tool/phase7_android_test'
    test_lock = (fixture_dir / 'pubspec.integration.lock').read_text()
    original_manifest = manifest.read_text()
    original_lock = lock.read_text()
    if original_manifest.count(DEV_MARKER) != 1 or INTEGRATION in original_manifest:
        raise ValueError('Production pubspec must not include integration_test')
    # The reviewed integration lock adds exactly the six SDK/test packages.
    # Refuse stale overlays rather than silently changing production resolution.
    blocks = re.split(r'(?=^  [a-zA-Z0-9_]+:\n)', test_lock, flags=re.MULTILINE)
    removed = set()
    retained = []
    for block in blocks:
        match = re.match(r'^  ([a-zA-Z0-9_]+):\n', block)
        if match and match.group(1) in ADDITIONS:
            removed.add(match.group(1))
        else:
            retained.append(block)
    if removed != ADDITIONS or ''.join(retained) != original_lock:
        raise ValueError('Integration lock no longer matches production lock')
    fixture = fixture_dir / 'phase7_android_test.dart.fixture'
    if not fixture.is_file():
        raise ValueError('Missing reviewed native integration fixture')
    if check_only:
        print('Production lock excludes the native test plugin; overlay matches exactly')
        return
    if os.environ.get('GITHUB_ACTIONS') != 'true' or os.environ.get('GYMLOG_ANDROID_SIGNING') != 'debug':
        raise ValueError('Integration overlay is for disposable debug CI only')
    target = root / 'integration_test/phase7_android_test.dart'
    if target.exists():
        raise ValueError('Refusing to overwrite an existing integration test')
    target.parent.mkdir(exist_ok=True)
    target.write_bytes(fixture.read_bytes())
    manifest.write_text(original_manifest.replace(DEV_MARKER, DEV_MARKER + INTEGRATION, 1))
    lock.write_text(test_lock)
    print('Locked native integration fixture enabled only for debug CI')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    prepare(ROOT, args.check)
