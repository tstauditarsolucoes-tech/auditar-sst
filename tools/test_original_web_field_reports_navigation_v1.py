#!/usr/bin/env python3
"""Regression check for patching the original home without reordering modules.

Run against the exact pre-patch / post-patch Dart files, with no Flutter SDK.
The compiled browser acceptance test separately exercises the real UI.
"""
import re
import sys
from pathlib import Path

before, after = (Path(p).read_text(encoding="utf-8") for p in sys.argv[1:3])


def module_ids(source):
    body = source.split("List<_ModuleData> get _modules => [", 1)[1].split(
        "List<_ModuleData> get _desktopMainModules", 1
    )[0]
    return re.findall(r"tutorialId:\s*'([^']+)'", body)


old, new = module_ids(before), module_ids(after)
assert "checklists" in old and "history" in old, "Unexpected original home"
assert new == [*old, "structured_reports"], (
    "Original side menu and module order must be preserved",
    old,
    new,
)
assert len(set(new)) == len(new), "Duplicate module identifier"
assert "bool get _showWebFieldReports=>sstWebFoundation.kIsWeb&&AuthService.isSignedIn" in after
assert "AuthService.isAdmin||AuthService.currentUser?.role.toLowerCase()=='tecnico'" in after
quick = after.split("Widget _quickBody", 1)[1].split("Widget _mobileBody", 1)[0]
desktop = after.split("Widget _completeDesktopBody", 1)[1].split(
    "Widget _desktopNavSectionTitle", 1
)[0]
for name, body in (("compact/mobile", quick), ("desktop", desktop)):
    assert "if(_showWebFieldReports)" in body, name
    assert "onTap:()=>_open(const SstFieldReportCompanyPicker())" in body or (
        "onPressed:()=>_open(const SstFieldReportCompanyPicker())" in body
    ), name
assert "'Central de Relatórios SST'" in quick and "'Central de Relatórios SST'" in desktop
print("WEB_FIELD_REPORTS_NAVIGATION_CONTRACT_OK", len(old), "original modules, one appended")
