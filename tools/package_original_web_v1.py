#!/usr/bin/env python3
"""Stage the original Web candidate, never deploy or change the Client Panel."""
import argparse
import hashlib
import json
import re
import shutil
import tempfile
from pathlib import Path

ORIGIN = 'https://auditar-sst-web.vercel.app'
REQUIRED = ('index.html', 'flutter_bootstrap.js', 'main.dart.js', 'sqlite3.wasm', 'sqflite_sw.js')
PROJECT = 'prj_7rceUWsSN44YTaUgv1vWjBTeBkRA'


def package(source, destination, config, commit):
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
    if ORIGIN.encode() not in js:
        raise ValueError('Web candidate was not compiled for the intended origin')
    if b'ORIGINAL_WEB_SQLITE_REOPEN_OK' in js:
        raise ValueError('Diagnostic build is not a publication candidate')
    for p in source.rglob('*'):
        if p.is_symlink() or p.name.startswith('.') or p.suffix.lower() in {'.pem', '.key', '.p12', '.db', '.sqlite', '.sqlite3', '.map'}:
            raise ValueError('Unexpected deployment entry: ' + p.name)
    settings = json.loads(config.read_text(encoding='utf-8'))
    if settings.get('rewrites', []) != [{'source': '/api/v1/:path*', 'destination': 'https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech/api/v1/:path*'}]:
        raise ValueError('Unexpected API route')
    if (source / 'vercel.json').exists():
        raise ValueError('Build already contains hosting configuration')
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
        stage = Path(tmp) / 'stage'
        shutil.copytree(source, stage)
        shutil.copyfile(config, stage / 'vercel.json')
        manifest = {p.relative_to(stage).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                    for p in sorted(stage.rglob('*')) if p.is_file()}
        stage.rename(destination)
    return {'project': PROJECT, 'origin': ORIGIN, 'commit': commit, 'sha256': manifest}


def self_test():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = root / 'build'; source.mkdir()
        config = root / 'vercel.json'
        config.write_text(json.dumps({'rewrites': [{'source': '/api/v1/:path*', 'destination': 'https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech/api/v1/:path*'}]}))
        for name in REQUIRED:
            (source / name).write_text('fixture')
        def rejects(message):
            try:
                package(source, root / 'rejected', config, 'a' * 40)
            except ValueError as error:
                assert message in str(error), str(error)
                assert not (root / 'rejected').exists()
            else:
                raise AssertionError('Expected rejection: ' + message)
        rejects('intended origin')
        (source / 'main.dart.js').write_text(ORIGIN + ' ORIGINAL_WEB_SQLITE_REOPEN_OK')
        rejects('Diagnostic build')
        (source / 'main.dart.js').write_text(ORIGIN)
        (source / '.env').write_text('synthetic fixture')
        rejects('Unexpected deployment entry')
        (source / '.env').unlink()
        (source / 'sqlite3.wasm').unlink()
        rejects('Missing Web asset')
        (source / 'sqlite3.wasm').write_text('fixture')
        result = package(source, root / 'valid', config, 'a' * 40)
        assert result['project'] == PROJECT and len(result['sha256']) == 6
        assert (root / 'valid' / 'vercel.json').is_file()
    print('WEB_PACKAGE_SELF_TEST_OK: valid package + 4 rejection scenarios; synthetic assets only')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--source', type=Path)
    parser.add_argument('--destination', type=Path)
    parser.add_argument('--config', type=Path, default=Path('deploy/web-original/vercel.json'))
    parser.add_argument('--commit')
    args = parser.parse_args()
    if args.self_test:
        self_test()
    elif not all((args.source, args.destination, args.commit)):
        parser.error('--source, --destination and --commit are required')
    else:
        print(json.dumps(package(args.source, args.destination, args.config, args.commit), indent=2))
