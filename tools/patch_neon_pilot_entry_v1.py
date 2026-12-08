"""Opt-in QA entrypoint for an assembled Flutter app. Never modifies legacy services."""
from pathlib import Path
import argparse
import hashlib
import shutil

FILES=("neon_device_auth_v1.dart","neon_sync_transport_v1.dart","neon_login_pilot_v1.dart","neon_integrated_entry_v1.dart","neon_external_reports_v1.dart","neon_external_photos_v1.dart","neon_external_photo_prepare_v1.dart","neon_company_followup_v1.dart")
IMPORT="import 'neon_pilot/neon_integrated_entry_v1.dart';"
ANCHOR="WidgetsFlutterBinding.ensureInitialized();"
GATE="\n  if (neonPilotEnabled) {\n    runApp(neonPilotApp());\n    return;\n  }"

def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def apply(root, sources):
    lib=root/"lib"
    main=lib/"main.dart"
    if not main.is_file() or not (root/"pubspec.yaml").is_file():
        raise ValueError("Expected assembled Auditar Flutter app")
    before={p.relative_to(root):digest(p) for p in lib.rglob("*.dart")}
    original=main.read_text(encoding="utf-8")
    target=lib/"neon_pilot"
    for name in FILES:
        if not (sources/name).is_file():
            raise ValueError("Missing pilot source: "+name)
    if IMPORT in original:
        if original.count(IMPORT)!=1 or original.count(GATE)!=1:
            raise ValueError("Ambiguous existing pilot gate")
        if any(not (target/name).is_file() or digest(target/name)!=digest(sources/name) for name in FILES):
            raise ValueError("Existing pilot sources differ")
        return
    if target.exists():
        raise ValueError("Pilot directory already exists")
    if original.count(ANCHOR)!=1 or "Future<void> main() async {" not in original or "runApp(" not in original:
        raise ValueError("Unrecognized main entrypoint; review required")
    # Insert before any legacy configuration, database or synchronization starts.
    if original.index(ANCHOR)>original.index("runApp("):
        raise ValueError("Unexpected initialization order")
    edited=IMPORT+"\n"+original.replace(ANCHOR,ANCHOR+GATE,1)
    target.mkdir()
    for name in FILES:
        shutil.copyfile(sources/name,target/name)
    main.write_text(edited,encoding="utf-8")
    changed=[str(p) for p,h in before.items() if p!=Path("lib/main.dart") and digest(root/p)!=h]
    if changed:
        raise RuntimeError("Unexpected legacy changes: "+str(changed))

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("app",type=Path)
    args=parser.parse_args()
    apply(args.app,Path(__file__).resolve().parent.parent/"feature_sources")
    print("NEON_PILOT_ENTRY_GATE_OK")
