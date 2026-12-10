#!/usr/bin/env python3
"""Verify the reviewed SQL inventory; never connect to or change a database."""
import json
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
manifest = json.loads((root / "docs/coordination-migrations-20261210.json").read_text())
directory = root / "central_neon/migrations"
expected = {**manifest["historical"], **manifest["added"]}
assert not set(manifest["historical"]) & set(manifest["added"])
assert manifest["execution_order"] == sorted(manifest["added"])
actual = {}
for p in directory.iterdir():
    if not p.is_file() or p.suffix != ".sql":
        raise SystemExit(f"Unexpected migration entry: {p.name}")
    # Hash the actual checked-out bytes with Git's configured text conversion.
    actual[p.name] = subprocess.check_output(
        ["git", "hash-object", "--path", str(p.relative_to(root)), str(p)],
        cwd=root, text=True).strip()
missing = sorted(set(expected) - set(actual))
extra = sorted(set(actual) - set(expected))
changed = sorted(n for n in set(actual) & set(expected) if actual[n] != expected[n])
if missing or extra or changed:
    raise SystemExit(f"Migration inventory requires review: missing={missing}, extra={extra}, changed={changed}")
print(f"SQL_INVENTORY_OK historical={len(manifest['historical'])} new={len(manifest['added'])}")
print("Reviewed candidate order: " + ", ".join(manifest["execution_order"]))
print("Inventory only; no SQL executed, no deployment or database connection.")
