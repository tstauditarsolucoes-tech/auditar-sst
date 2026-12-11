#!/usr/bin/env python3
"""Install photographic evidence pilot AFTER existing document center assembly."""
from pathlib import Path
import re
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
MARK = "SstActivityPhotoScreen(company: widget.company)"
IMPORT = "import 'sst_activity_photo_screen.dart';\n"

def bind(text):
    if MARK in text:
        if text.count(MARK) != 1 or text.count(IMPORT) != 1:
            raise ValueError("Inconsistent photographic document route")
        return text
    if "class DocumentCenterScreen" not in text or "widget.company" not in text:
        raise ValueError("Unknown document center")
    pattern = r"(\bScaffold\s*\(\s*)(?=appBar\s*:)"
    matches = list(re.finditer(pattern, text))
    if len(matches) != 1 or "floatingActionButton:" in text:
        raise ValueError("Ambiguous document center scaffold; manual review required")
    route = (
        "floatingActionButton: FloatingActionButton.extended(\n"
        "        onPressed: busy ? null : () => Navigator.of(context).push(\n"
        "          MaterialPageRoute(builder: (_) => " + MARK + ")),\n"
        "        icon: const Icon(Icons.camera_alt_outlined),\n"
        "        label: const Text('Registro fotográfico')),\n      "
    )
    if not re.search(r"\bbusy\b", text):
        raise ValueError("Unknown busy-state contract")
    point = matches[0].end()
    return IMPORT + text[:point] + route + text[point:]

def install(app):
    screen = app / "lib/screens/document_center_screen.dart"
    original = screen.read_text(encoding="utf-8")
    changed = bind(original)
    destinations = [
        ("sst_activity_photo_pdf_v1.dart", "lib/services/sst_activity_photo_pdf.dart"),
        ("sst_activity_photo_screen_v1.dart", "lib/screens/sst_activity_photo_screen.dart"),
        ("sst_activity_photo_pdf_test_v1.dart", "test/sst_activity_photo_pdf_test.dart"),
    ]
    for name, dest in destinations:
        src = ROOT / "feature_sources" / name
        if not src.is_file():
            raise FileNotFoundError(src)
    for name, dest in destinations:
        out = app / dest
        out.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / "feature_sources" / name, out)
    screen.write_text(changed, encoding="utf-8", newline="\n")
    print("SST_ACTIVITY_PHOTO_ROUTE_INSTALLED")

def self_test():
    source = (ROOT / "feature_sources/document_center_screen.dart").read_text(encoding="utf-8")
    updated = bind(source)
    assert updated.count(MARK) == 1
    assert bind(updated) == updated
    assert updated.startswith(IMPORT)
    try:
        bind("class DocumentCenterScreen {}")
    except ValueError:
        pass
    else:
        raise AssertionError("Unknown document center accepted")
    print("SST_ACTIVITY_PHOTO_ROUTE_SELF_TEST_OK")

if __name__ == "__main__":
    if sys.argv[1] == "--self-test":
        self_test()
    else:
        install(Path(sys.argv[1]))
