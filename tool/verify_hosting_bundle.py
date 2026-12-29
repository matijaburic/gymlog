#!/usr/bin/env python3
"""Validate a static Hosting candidate and print a reproducible manifest hash.

This never uploads anything or examines/decrypts signing material. Run on a
fresh Flutter output, not on a directory holding a user export.
"""
import argparse
import hashlib
import json
from pathlib import Path


REQUIRED = (
    'index.html', 'flutter_bootstrap.js', 'manifest.json', 'favicon.png',
    'icons/Icon-192.png', 'icons/Icon-512.png',
)
DENIED_SUFFIXES = {'.apk', '.aab', '.jks', '.keystore', '.pem', '.p12', '.pfx',
                   '.csv', '.sqlite', '.db', '.zip', '.cms', '.tar', '.gz', '.map'}


def verify(bundle: Path):
    if bundle.is_symlink() or not bundle.is_dir():
        raise ValueError('Expected an ordinary Flutter build directory')
    for path in REQUIRED:
        if not (bundle / path).is_file():
            raise ValueError(f'Missing expected asset: {path}')
    entries = []
    for path in sorted(bundle.rglob('*')):
        name = path.relative_to(bundle)
        if (path.is_symlink() or any(piece.startswith('.') for piece in name.parts)
                or path.suffix.lower() in DENIED_SUFFIXES
                or any(piece in {'node_modules', 'private', 'exports'} for piece in name.parts)
                or 'service-account' in path.name.lower()):
            raise ValueError(f'Unexpected file or directory: {name}')
        if path.is_file():
            with path.open('rb') as handle:
                digest = hashlib.file_digest(handle, 'sha256').hexdigest()
            entries.append([name.as_posix(), path.stat().st_size, digest])
    index = (bundle / 'index.html').read_text(encoding='utf-8')
    manifest = json.loads((bundle / 'manifest.json').read_text(encoding='utf-8'))
    if ('<html lang="hr">' not in index or '<base href="/">' not in index
            or 'flutter_bootstrap.js' not in index or 'manifest.json' not in index
            or manifest.get('lang') != 'hr' or manifest.get('display') != 'standalone'
            or manifest.get('start_url') != './' or manifest.get('scope') != './'):
        raise ValueError('Unexpected PWA root configuration')
    for icon in manifest.get('icons', []):
        if not isinstance(icon.get('src'), str) or not (bundle / icon['src']).is_file():
            raise ValueError('Manifest icon missing')
    if not ((bundle / 'main.dart.js').is_file() or (bundle / 'main.dart.wasm').is_file()):
        raise ValueError('Missing compiled application')
    encoded = json.dumps(entries, separators=(',', ':'), ensure_ascii=True).encode()
    return {'files': len(entries), 'bytes': sum(e[1] for e in entries),
            'manifestSha256': hashlib.sha256(encoded).hexdigest()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('bundle', type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(verify(args.bundle), sort_keys=True))
    except (OSError, ValueError) as exc:
        parser.exit(1, f'Hosting bundle validation failed: {exc}\n')


if __name__ == '__main__':
    main()
