import json
import tempfile
import unittest
from pathlib import Path

from verify_hosting_bundle import REQUIRED, verify


class HostingTests(unittest.TestCase):
    def test_scoped_hosting_config(self):
        root = Path(__file__).resolve().parent.parent
        config = json.loads((root / 'firebase.hosting.json').read_text())
        self.assertEqual(set(config), {'hosting'})
        hosting = config['hosting']
        self.assertEqual(set(hosting), {'public', 'ignore', 'headers', 'rewrites'})
        self.assertEqual(hosting['public'], 'build/web')
        self.assertEqual(hosting['rewrites'], [{'source': '**', 'destination': '/index.html'}])
        headers = {h['key']: h['value'] for h in hosting['headers'][0]['headers']}
        self.assertEqual(headers['Cache-Control'], 'no-cache')
        self.assertEqual(headers['X-Frame-Options'], 'DENY')
        self.assertEqual(headers['X-Content-Type-Options'], 'nosniff')

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for name in REQUIRED + ('main.dart.js',):
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('synthetic')
        (self.root / 'index.html').write_text('<html lang="hr"><base href="/"><link href="manifest.json"><script src="flutter_bootstrap.js"></script>')
        (self.root / 'manifest.json').write_text(json.dumps({
            'lang': 'hr', 'display': 'standalone', 'start_url': './', 'scope': './',
            'icons': [{'src': 'icons/Icon-192.png'}],
        }))

    def test_deterministic_digest_and_changed_asset(self):
        first = verify(self.root)
        self.assertEqual(first, verify(self.root))
        (self.root / 'main.dart.js').write_text('different synthetic build')
        self.assertNotEqual(first['manifestSha256'], verify(self.root)['manifestSha256'])

    def test_disallowed_payload(self):
        for name in ('real.csv', 'signing.p12', '.env', 'debug.apk', 'main.dart.js.map',
                     'firebase.json', 'credentials.json', 'workouts-export.json',
                     'serviceAccount.json', 'assets/credentials.json',
                     'canvaskit/unexpected.js'):
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('synthetic')
            with self.assertRaises(ValueError):
                verify(self.root)
            path.unlink()
        link = self.root / 'other.js'
        link.symlink_to(self.root / 'main.dart.js')
        with self.assertRaises(ValueError):
            verify(self.root)

    def test_invalid_pwa_or_missing_program(self):
        (self.root / 'main.dart.js').unlink()
        with self.assertRaises(ValueError):
            verify(self.root)


if __name__ == '__main__':
    unittest.main()
