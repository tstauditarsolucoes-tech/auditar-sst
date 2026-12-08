#!/usr/bin/env python3
"""Opt-in assembly patch for QA, never called by production builds.
Connects the exact original producer to the native session without modifying
its body. Merely assembling the app does not invoke or send any snapshot.
"""
import hashlib
import re
import sys
from pathlib import Path

EXPECTED = "a6636434fbec7afe746b805891aec8006a2baf581cd171492a55907b90fda652"
IMPORT = "import '../neon_pilot/neon_device_auth_v1.dart';"
BRIDGE = """
// Native management bridge — explicit QA invocation only.
// No legacy sync, scheduler, automatic import or publication.
Future<Map<String,dynamic>> prepareOriginalManagementDraft(
  NeonDeviceAuth auth, Company company, String centralCompanyId, {
  required bool confirmedNewDataSource,
}) async {
  if (!confirmedNewDataSource) {
    throw StateError('New operational source must be confirmed before reading.');
  }
  final profile = auth.profile;
  if (profile == null) throw StateError('Authentication required.');
  final allowed = profile.companies.where((c) =>
    c.id == centralCompanyId &&
    (c.role == 'technician' || c.role == 'auditar_admin') &&
    (c.id == company.id || (c.legacyId != null && c.legacyId == company.id))
  ).toList();
  if (allowed.length != 1) throw StateError('Company not authorized.');
  final source = await ManagementPanelService.buildSnapshot(company);
  if (!identical(auth.profile, profile)) {
    throw StateError('Session or profile changed.');
  }
  return auth.prepareManagementSnapshot(
    centralCompanyId, Map<String,dynamic>.from(source),
  );
}
"""

def patch(root):
    service = root / "lib/services/management_panel_service.dart"
    original = service.read_bytes()
    text = original.decode("utf-8")
    if IMPORT in text:
        if not text.endswith(BRIDGE):
            raise RuntimeError("Unexpected existing native bridge")
        restored = text.removeprefix(IMPORT + "\n").removesuffix(BRIDGE)
        if hashlib.sha256(restored.encode("utf-8")).hexdigest() != EXPECTED:
            raise RuntimeError("Original producer changed")
        return
    if hashlib.sha256(original).hexdigest() != EXPECTED:
        raise RuntimeError("Producer hash differs; review actual source before integration")
    if not re.search(r"\bclass\s+ManagementPanelService\b", text):
        raise RuntimeError("Unexpected original service")
    for name in ("neon_device_auth_v1.dart", "neon_sync_transport_v1.dart"):
        if not (root / "lib/neon_pilot" / name).is_file():
            raise RuntimeError("Native session not assembled")
    # Preserve every byte of the original service, add only import and adapter.
    service.write_bytes((IMPORT + "\n").encode("utf-8") + original + BRIDGE.encode("utf-8"))

if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: patch_management_native_bridge_v1.py APP")
    patch(Path(sys.argv[1]))
    print("MANAGEMENT_ORIGINAL_BRIDGE_ASSEMBLED_NO_SYNC")
