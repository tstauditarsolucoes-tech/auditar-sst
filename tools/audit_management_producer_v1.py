#!/usr/bin/env python3
"""Read-only audit of the actual Flutter snapshot producer used by both builds.
No business data, credentials, generated snapshots or source lines are logged.
A literal-key inventory is diagnostic, not proof of correct calculations.
"""
import json
import re
import tempfile
import zipfile
from pathlib import Path
import hashlib

ROOT = Path(__file__).resolve().parents[1]
SOURCE = "Auditar_SST_v1_5_dashboard/lib/services/management_panel_service.dart"
EXPECTED = (
    "agenda agendaSummary company companySectors extinguisherSummary extinguishers "
    "improvementSummary improvements missingRequiredTrainings monthlyTrend "
    "openNonConformities pendingActions periodComparison recentActivities "
    "recentInspections safetyObservationSummary safetyObservations sectors "
    "sstScore summary trainingAlerts trainingRecords trainingSummary updatedAt "
    "workforceSummary"
).split()
KEY = re.compile(r"""['"]([A-Za-z][A-Za-z0-9_]*)['"]\s*:""")
DECL = re.compile(r"\b(?:static\s+)?Future\s*<[^;\n]+?>\s+([A-Za-z_]\w*)\s*\(")

def audit():
    patch = ROOT / "tools/patch_management_snapshot.py"
    with zipfile.ZipFile(ROOT / "Auditar_SST_v1.5_dashboard_completo.zip") as z:
        candidates = [n for n in z.namelist() if n.rstrip("/").endswith(SOURCE)]
        if len(candidates) != 1:
            raise RuntimeError("Expected exactly one original management service")
        raw = z.read(candidates[0])
    override = ROOT / "source_overrides" / SOURCE
    selected = override.read_bytes() if override.is_file() else raw
    # The same patch used by build-apk.yml, with a temporary file only.
    with tempfile.TemporaryDirectory() as tmp:
        from runpy import run_path
        fn = run_path(str(patch))["patch"]
        service = Path(tmp) / "management_panel_service.dart"
        service.write_bytes(selected)
        fn(service)
        patched = service.read_bytes()
    src = patched.decode("utf-8")
    keys = set(KEY.findall(src))
    methods = sorted(set(DECL.findall(src)))
    # Capture only a restricted Dart declaration, not implementation or literals.
    declarations = re.findall(
        r"\bstatic\s+Future\s*<[\w<>, ?]+>\s+buildSnapshot\s*\([\w<>, ?{}\[\]\n\r\t]*\)\s*async\b",
        src,
    )
    if len(declarations) != 1:
        raise RuntimeError("Original buildSnapshot signature requires manual inspection")
    signature = " ".join(declarations[0].split())
    report = {
        "build_snapshot_signature": signature,
        "original_sha256": hashlib.sha256(raw).hexdigest(),
        "effective_sha256": hashlib.sha256(patched).hexdigest(),
        "source": SOURCE,
        "override_present": override.is_file(),
        "expected_key_literals_present": sorted(set(EXPECTED) & keys),
        "expected_key_literals_not_found": sorted(set(EXPECTED) - keys),
        "async_method_names": methods,
        "legacy_transport_markers": {
            "syncCompany": bool(re.search(r"\bsyncCompany\s*\(", src)),
            "AppsScriptHttp": "AppsScriptHttp" in src,
            "management_panel_sync_key": "management_panel_sync_key" in src,
        },
        "limitations": "Literal inventory only; not a runtime payload, field semantics, privacy or authorization test.",
    }
    print(json.dumps(report, indent=2, ensure_ascii=False))

if __name__ == "__main__":
    audit()
