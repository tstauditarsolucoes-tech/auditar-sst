"""Wire name search into existing checklist filters without changing persistence.

The source is assembled by CI. An unknown filter is a blocking condition,
not permission to insert an unconnected search widget.
"""
from pathlib import Path
import argparse
import re
import shutil
import unittest

REPO = Path(__file__).resolve().parents[1]
SCREENS = ("lib/screens/new_inspection_screen.dart", "lib/screens/checklist_templates_screen.dart")
# Preserve other predicates in the original filter, such as category and access.
PATTERN = re.compile(
    r"(?P<name>\b[A-Za-z_]\w*\.name)\s*\.toLowerCase\(\)\s*\.contains\("
    r"\s*(?P<query>[A-Za-z_]\w*(?:\.[A-Za-z_]\w*|\.(?:trim|toLowerCase)\(\))*)\s*\)"
)
IMPORT = "import '../services/checklist_name_search.dart';\n"

def transform(source):
    if IMPORT in source:
        raise ValueError("Search patch already applied")
    if "ChecklistNameSearch." in source:
        raise ValueError("Unknown search implementation")
    updated, count = PATTERN.subn(
        lambda m: "ChecklistNameSearch.matches(" + m.group("name") + ", " + m.group("query") + ")",
        source)
    if count == 0:
        return source, 0
    if count > 4:
        raise ValueError("Unexpected number of search predicates")
    marker = re.search(r"(?m)^import\s+['\"]", updated)
    if marker is None:
        raise ValueError("No import anchor")
    updated = updated[:marker.start()] + IMPORT + updated[marker.start():]
    return updated, count

def apply(root):
    pending = []
    counts = {}
    for rel in SCREENS:
        p = root / rel
        old = p.read_text(encoding="utf-8")
        new, count = transform(old)
        counts[rel] = count
        if count:
            pending.append((p, new))
        else:
            # Emit only source lines containing relevant filter predicates, not
            # full files or runtime data, to diagnose unfamiliar UI structure.
            for line in old.splitlines():
                if ".contains(" in line and any(k in line.lower() for k in ("name", "query", "search", "filter")):
                    print("CHECKLIST_FILTER_ANCHOR", rel, line.strip()[:180])
    if not counts[SCREENS[0]]:
        raise ValueError("No recognized name filter in inspection selector; search not wired")
    for dst in ("lib/services/checklist_name_search.dart", "test/checklist_name_search_test.dart"):
        if (root / dst).exists():
            raise ValueError("Unexpected existing search file")
    for p, content in pending:
        p.write_text(content, encoding="utf-8", newline="\n")
    shutil.copyfile(REPO / "feature_sources/checklist_name_search_v1.dart", root / "lib/services/checklist_name_search.dart")
    shutil.copyfile(REPO / "feature_sources/checklist_name_search_test_v1.dart", root / "test/checklist_name_search_test.dart")
    print("CHECKLIST_SEARCH_WIRED", counts)

class Tests(unittest.TestCase):
    def test_name_filter(self):
        original = "import 'a.dart';\nfinal result = rows.where((t) => t.name.toLowerCase().contains(query) && t.allowed);"
        new, count = transform(original)
        self.assertEqual(count, 1)
        self.assertIn("ChecklistNameSearch.matches(t.name, query) && t.allowed", new)
        self.assertIn(IMPORT, new)
    def test_other_filter_unchanged(self):
        original = "import 'a.dart';\nfinal x = row.description.toLowerCase().contains(query);"
        self.assertEqual(transform(original), (original, 0))
    def test_normalized_query(self):
        original = "import 'a.dart';\nfinal x = row.name.toLowerCase().contains(search.text.trim().toLowerCase());"
        new, count = transform(original)
        self.assertEqual(count, 1)
        self.assertIn("ChecklistNameSearch.matches(row.name, search.text.trim().toLowerCase())", new)
    def test_repeat_rejected(self):
        new, _ = transform("import 'a.dart';\nfinal x = t.name.toLowerCase().contains(q);")
        with self.assertRaises(ValueError):
            transform(new)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", nargs="?", type=Path)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        unittest.main(argv=["self-test"])
    elif args.root:
        apply(args.root)
    else:
        parser.error("Use ROOT or --self-test")
