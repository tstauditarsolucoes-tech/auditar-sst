#!/usr/bin/env python3
"""Stage the original Fly Web candidate; never deploy or change the Client Panel."""
import argparse
import hashlib
import json
import re
import shutil
import tempfile
from pathlib import Path

ORIGIN = 'https://auditar-sst-prod.fly.dev'
EPOCH = 'sst-producao-limpa-20261222'
REQUIRED = ('index.html', 'flutter_bootstrap.js', 'main.dart.js', 'sqlite3.wasm', 'sqflite_sw.js')
PROJECT = 'auditar-sst-prod'


def package(source, destination, commit):
    source, destination = source.resolve(), destination.resolve()
    if not re.fullmatch(r'[0-9a-f]{40}', commit):
        raise ValueError('Expected exact Git commit SHA')
    if destination.exists() or source == destination or source in destination.parents:
        raise ValueError('Use a new staging directory outside the build')
    for name in REQUIRED:
        p = source / name
        if not p.is_file() or not p.stat().st_size:
            raise ValueError('Missing Web asset: ' + name)
    js = (source / 'main.dart.js').read_bytes()
    if ORIGIN.encode() not in js or EPOCH.encode() not in js:
        raise ValueError('Web candidate was not compiled for the intended origin and epoch')
    if b'ORIGINAL_WEB_SQLITE_REOPEN_OK' in js:
        raise ValueError('Diagnostic build is not a publication candidate')
    for p in source.rglob('*'):
        if p.is_symlink() or p.name.startswith('.') or p.suffix.lower() in {'.pem', '.key', '.p12', '.db', '.sqlite', '.sqlite3'} or (p.suffix.lower() == '.map' and not p.is_file()):
            raise ValueError('Unexpected deployment entry: ' + p.name)
    if (source / 'vercel.json').exists():
        raise ValueError('Old hosting configuration is forbidden')
    if not re.search(r'<base\s+href=["\']/["\']\s*/?>', (source / 'index.html').read_text(encoding='utf-8'), re.I):
        raise ValueError('Expected Web root base href')
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
        stage = Path(tmp) / 'stage'
        # Source maps are debugging assets, not runtime files. Never publish them.
        shutil.copytree(source, stage, ignore=lambda directory, names: [name for name in names if Path(name).suffix.lower() == '.map'])
        manifest = {p.relative_to(stage).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                    for p in sorted(stage.rglob('*')) if p.is_file()}
        stage.rename(destination)
    return {'project': PROJECT, 'origin': ORIGIN, 'commit': commit, 'sha256': manifest}


def verify_package(staged, manifest, commit):
    """Check exact file set and bytes before using a staged candidate."""
    if not re.fullmatch(r'[0-9a-f]{40}', commit):
        raise ValueError('Expected exact Git commit SHA')
    if not isinstance(manifest, dict) or set(manifest) != {'project', 'origin', 'commit', 'sha256'}:
        raise ValueError('Invalid package manifest')
    if (manifest['project'], manifest['origin'], manifest['commit']) != (PROJECT, ORIGIN, commit):
        raise ValueError('Unexpected package identity')
    expected = manifest['sha256']
    if not isinstance(expected, dict) or not expected or not all(
            isinstance(name, str) and isinstance(digest, str) and re.fullmatch(r'[0-9a-f]{64}', digest)
            for name, digest in expected.items()):
        raise ValueError('Invalid package checksums')
    if staged.is_symlink() or not staged.is_dir():
        raise ValueError('Invalid staging directory')
    actual = {}
    for p in sorted(staged.rglob('*')):
        if p.is_symlink() or p.name.startswith('.') or p.suffix.lower() in {'.pem', '.key', '.p12', '.db', '.sqlite', '.sqlite3', '.map'}:
            raise ValueError('Unexpected deployment entry: ' + p.name)
        if p.is_file():
            actual[p.relative_to(staged).as_posix()] = hashlib.sha256(p.read_bytes()).hexdigest()
    if actual != expected:
        raise ValueError('Package content or checksum mismatch')
    if not set(REQUIRED).issubset(actual) or 'vercel.json' in actual:
        raise ValueError('Missing Web asset in manifest')
    js = (staged / 'main.dart.js').read_bytes()
    if ORIGIN.encode() not in js or EPOCH.encode() not in js or b'ORIGINAL_WEB_SQLITE_REOPEN_OK' in js:
        raise ValueError('Unexpected compiled Web origin or diagnostic build')
    if not re.search(r'<base\s+href=["\']/["\']\s*/?>', (staged / 'index.html').read_text(encoding='utf-8'), re.I):
        raise ValueError('Unexpected Web root base href')
    return {'verified': True, 'project': PROJECT, 'commit': commit, 'files': len(actual)}


def self_test():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = root / 'build'; source.mkdir()
        for name in REQUIRED:
            (source / name).write_text('fixture')
        (source / 'index.html').write_text('<base href="/">')
        def rejects(message):
            try:
                package(source, root / 'rejected', 'a' * 40)
            except ValueError as error:
                assert message in str(error), str(error)
                assert not (root / 'rejected').exists()
            else:
                raise AssertionError('Expected rejection: ' + message)
        rejects('intended origin')
        (source / 'main.dart.js').write_text(ORIGIN + ' ' + EPOCH + ' ORIGINAL_WEB_SQLITE_REOPEN_OK')
        rejects('Diagnostic build')
        (source / 'main.dart.js').write_text(ORIGIN + ' ' + EPOCH)
        (source / '.env').write_text('synthetic fixture')
        rejects('Unexpected deployment entry')
        (source / '.env').unlink()
        (source / 'sqlite3.wasm').unlink()
        rejects('Missing Web asset')
        (source / 'sqlite3.wasm').write_text('fixture')
        (source / 'flutter.js.map').write_text('debug only')
        result = package(source, root / 'valid', 'a' * 40)
        assert (source / 'flutter.js.map').is_file()
        assert not (root / 'valid' / 'flutter.js.map').exists()
        assert result['project'] == PROJECT and len(result['sha256']) == 5
        assert not (root / 'valid' / 'vercel.json').exists()
        staged = root / 'valid'
        assert verify_package(staged, result, 'a' * 40)['files'] == 5
        def rejects_verify(message, manifest=result, commit='a' * 40):
            try:
                verify_package(staged, manifest, commit)
            except ValueError as error:
                assert message in str(error), str(error)
            else:
                raise AssertionError('Expected verification rejection: ' + message)
        rejects_verify('identity', commit='b' * 40)
        (staged / 'flutter.js.map').write_text('forbidden debug asset')
        rejects_verify('Unexpected deployment entry')
        (staged / 'flutter.js.map').unlink()
        (staged / 'main.dart.js').write_text(ORIGIN + ' ' + EPOCH + ' modified')
        rejects_verify('checksum mismatch')
        (staged / 'main.dart.js').write_text(ORIGIN + ' ' + EPOCH)
        (staged / 'extra.txt').write_text('unexpected')
        rejects_verify('checksum mismatch')
        (staged / 'extra.txt').unlink()
        (staged / 'sqlite3.wasm').unlink()
        rejects_verify('checksum mismatch')
    print('WEB_PACKAGE_SELF_TEST_OK: package and verification; 9 rejection scenarios and source-map exclusion; synthetic assets only')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--source', type=Path)
    parser.add_argument('--destination', type=Path)
    parser.add_argument('--commit')
    parser.add_argument('--verify', type=Path, help='Existing staging directory; no files are modified')
    parser.add_argument('--manifest', type=Path, help='JSON emitted by package step')
    args = parser.parse_args()
    if args.self_test:
        self_test()
    elif args.verify is not None:
        if not args.manifest or not args.commit:
            parser.error('--verify requires --manifest and --commit')
        print(json.dumps(verify_package(args.verify, json.loads(args.manifest.read_text(encoding='utf-8')), args.commit)))
    elif not all((args.source, args.destination, args.commit)):
        parser.error('--source, --destination and --commit are required')
    else:
        print(json.dumps(package(args.source, args.destination, args.commit), indent=2))
