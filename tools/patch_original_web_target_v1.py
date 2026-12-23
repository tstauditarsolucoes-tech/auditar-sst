#!/usr/bin/env python3
"""Select the pinned Fly target of the production-mode original Web build.

Apply last, after the exact publication and media patches. The default stays
production. --dart-define=SST_NEON_WEB_TARGET=homologacao pins the existing
Fly QA app and its own epoch; any other value blocks the central login. The
QA-mode guard keeps comparing with the real production pair, and with the
homologation pair too. No screen, native build or Client Panel change.
"""
from pathlib import Path
import argparse, hashlib

BASE = {
    'lib/neon_pilot/neon_original_session_v1.dart': 'd655cc6abefb4135a8bdb75f482ca09469cc8ad936d0454ceb014156775402b3',
    'lib/neon_pilot/neon_sync_transport_v1.dart': '268063061c4e7e54271d82342489721ca2236ddd70e92468b474e81d001ed0d1',
}
TEST = ('neon_original_web_target_v1_test.dart', 'test/neon_original_web_target_v1_test.dart')


def once(s, a, b):
    if s.count(a) != 1:
        raise ValueError('Unexpected anchor: ' + a[:100])
    return s.replace(a, b, 1)


def session(s):
    s = once(s, "const neonWebProductionOrigin='https://auditar-sst-prod.fly.dev';\n"
                "const neonWebProductionEpoch='sst-producao-limpa-20261222';\n",
             "// Pinned Fly target of the production-mode Web build. Homologation is the\n"
             "// existing QA app with its own epoch; any other value blocks the login.\n"
             "const neonWebTarget=String.fromEnvironment('SST_NEON_WEB_TARGET',defaultValue:'producao');\n"
             "const neonWebTargetValid=neonWebTarget=='producao'||neonWebTarget=='homologacao';\n"
             "const neonWebRealProductionOrigin='https://auditar-sst-prod.fly.dev';\n"
             "const neonWebRealProductionEpoch='sst-producao-limpa-20261222';\n"
             "const neonWebHomologationOrigin='https://auditar-sst-qa.fly.dev';\n"
             "const neonWebHomologationEpoch='sst-homologacao-fly-20261223';\n"
             "const neonWebProductionOrigin=neonWebTarget=='homologacao'?neonWebHomologationOrigin:neonWebRealProductionOrigin;\n"
             "const neonWebProductionEpoch=neonWebTarget=='homologacao'?neonWebHomologationEpoch:neonWebRealProductionEpoch;\n")
    s = once(s, "  if(production)return web&&origin==neonWebProductionOrigin&&epoch==neonWebProductionEpoch;\n",
             "  if(production)return web&&neonWebTargetValid&&origin==neonWebProductionOrigin&&epoch==neonWebProductionEpoch;\n"
             "  // A target override never applies to QA mode.\n"
             "  if(neonWebTarget!='producao')return false;\n")
    s = once(s, "    configured.origin!=neonWebProductionOrigin&&epoch!=neonWebProductionEpoch;\n",
             "    configured.origin!=neonWebRealProductionOrigin&&epoch!=neonWebRealProductionEpoch&&\n"
             "    configured.origin!=neonWebHomologationOrigin&&epoch!=neonWebHomologationEpoch;\n")
    return s


def transport(s):
    return once(s, "epoch=='sst-producao-limpa-20261222'",
                "epoch==(const String.fromEnvironment('SST_NEON_WEB_TARGET',defaultValue:'producao')=='homologacao'"
                "?'sst-homologacao-fly-20261223':'sst-producao-limpa-20261222')")


def main(root):
    for name, fn in zip(BASE, [session, transport]):
        p = root / name
        raw = p.read_bytes()
        if hashlib.sha256(raw).hexdigest() != BASE[name]:
            raise ValueError('Source checkpoint mismatch: ' + name)
        out = fn(raw.decode().replace('\r\n', '\n'))
        if b'\r\n' in raw:
            out = out.replace('\n', '\r\n')
        p.write_bytes(out.encode())
    source, target = TEST
    p = root / target
    if p.exists():
        raise ValueError('Unexpected new file: ' + target)
    p.write_bytes((Path(__file__).parent / 'web_target_v1' / source).read_bytes())
    print('WEB_TARGET_CHECKPOINT_OK')


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('root', type=Path)
    main(ap.parse_args().root)
