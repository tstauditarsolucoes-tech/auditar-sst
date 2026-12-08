#!/usr/bin/env python3
"""Build a source-only, closed-by-default Neon Functions candidate ZIP.
No secrets, tests, production deployment or user data are included.
The entrypoint must be reviewed before changing the release flag.
"""
import hashlib
import json
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "central_neon"
ENTRY = "neon-functions-entry.mjs"
IMPORT = re.compile(r"""(?:\bfrom\s*|\bimport\s*\(\s*|\bimport\s*|\bnew URL\(\s*)['"](\./[a-zA-Z0-9_.-]+\.mjs)['"]""")

def package(output):
    entry = (SOURCE / ENTRY).read_text(encoding="utf-8")
    if "releaseEnabled:false" not in entry or "releaseEnabled:true" in entry:
        raise RuntimeError("Candidate must remain closed")
    pending = [ENTRY]
    files = {}
    while pending:
        name = pending.pop()
        if name in files:
            continue
        if not re.fullmatch(r"[a-zA-Z0-9_-]+\.mjs", name) or name.endswith(".test.mjs"):
            raise RuntimeError("Invalid dependency")
        path = SOURCE / name
        if path.is_symlink() or not path.is_file():
            raise RuntimeError("Missing runtime dependency: " + name)
        raw = path.read_bytes()
        files[name] = raw
        pending.extend(x[2:] for x in IMPORT.findall(raw.decode("utf-8")))
    deps = json.loads((SOURCE / "package.json").read_text(encoding="utf-8"))["dependencies"]
    files["package.json"] = json.dumps({
        "name": "auditar-sst-neon-homologacao", "private": True,
        "type": "module", "engines": {"node": "24.x"},
        "dependencies": deps,
    }, indent=2).encode()
    files["index.mjs"] = files.pop(ENTRY)
    manifest = {"environment": "homologacao", "releaseEnabled": False,
                "files": {name: hashlib.sha256(raw).hexdigest() for name, raw in sorted(files.items())}}
    output = Path(output)
    if output.exists():
        raise RuntimeError("Output already exists")
    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output, "x", compression=zipfile.ZIP_DEFLATED) as archive:
        for name, raw in sorted(files.items()):
            info = zipfile.ZipInfo(name)
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, raw)
        archive.writestr("SST-MANIFEST.json", json.dumps(manifest, indent=2))
    with zipfile.ZipFile(output) as archive:
        if archive.testzip() is not None:
            raise RuntimeError("ZIP corrupted")
    print(json.dumps({"files": len(files), "sha256": hashlib.sha256(output.read_bytes()).hexdigest(), "deployed": False}))

if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: package_neon_functions_v1.py OUTPUT.zip")
    package(sys.argv[1])
