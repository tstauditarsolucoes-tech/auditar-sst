"""Add equipment models to the existing ready_checklists.dart, never delete models.

Fail closed on unfamiliar Dart structure. Existing aliases are audited, not overwritten.
No database, sync, AI, PDF or UI code changes. Run on an assembled test tree only.
"""
import argparse
import json
from pathlib import Path
import re
import unicodedata
import unittest
import tempfile

CATALOG = Path(__file__).resolve().parents[1] / "feature_sources/equipment_checklists_catalog_v1.json"
REF = "ready-logistica-recebimento"
FIELDS = re.compile(r"(?m)^\s*(\w+):\s*'((?:\\.|[^'\\])*)'\s*,\s*$")

def normalize(text):
    return " ".join(re.findall(r"[a-z0-9]+", unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()))

def matches(name, alias):
    return " " + normalize(alias) + " " in " " + normalize(name) + " "

def dart(value):
    return "'" + value.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$") + "'"

def unquote(value):
    return value.replace("\\'", "'").replace("\\$", "$").replace("\\\\", "\\")

def blocks(source):
    # The existing generated library uses individual ReadyChecklistDefinition
    # constructors. Locate only calls beginning with an actual named id.
    pattern = r"ReadyChecklistDefinition\(\s*id:\s*'((?:\\.|[^'\\])*)'"
    for m in re.finditer(pattern, source):
        start = m.start()
        depth = 0
        quote = None
        escaped = False
        end = None
        for i in range(source.index("(", start), len(source)):
            ch = source[i]
            if quote:
                if escaped:
                    escaped = False
                elif ch == "\\":
                    escaped = True
                elif ch == quote:
                    quote = None
                continue
            if ch in ("'", '"'):
                quote = ch
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    end = i + 1
                    break
        if end is None:
            raise ValueError("Unclosed checklist definition")
        b = source[start:end]
        name = re.search(r"\bname:\s*'((?:\\.|[^'\\])*)'", b)
        if not name:
            raise ValueError("Checklist without recognized name")
        yield (unquote(m.group(1)), unquote(name.group(1)), start, end, b)

def validate(catalog):
    ids, names = set(), set()
    for m in catalog:
        if not re.fullmatch(r"ready-equip-auditar-[a-z0-9-]+", m["id"]) or m["id"] in ids:
            raise ValueError("Duplicate/invalid candidate id")
        name = normalize(m["name"])
        if not name or name in names or not m["aliases"]:
            raise ValueError("Duplicate name or missing aliases")
        ids.add(m["id"])
        names.add(name)
        if not 6 <= len(m["items"]) <= 25:
            raise ValueError("Checklist item count outside target")
        questions = set()
        for item in m["items"]:
            question = normalize(item["text"])
            if not question or question in questions or item["priority"] not in ("Alta", "Crítica", "Média", "Baixa"):
                raise ValueError("Duplicate or invalid question")
            if not item["reference"] or not item["category"]:
                raise ValueError("Missing reference/category")
            questions.add(question)

def header_for(block, model):
    # Clone only the shape of metadata from a known actual definition.
    # No assumptions about unknown metadata or post-list fields.
    sep = re.search(r"(?m)^\s*items:\s*\[\s*\n", block)
    if not sep or not re.search(r"\]\s*,?\s*\)$", block):
        raise ValueError("Unknown checklist items format")
    raw = block[len("ReadyChecklistDefinition("):sep.start()]
    fields = list(FIELDS.finditer(raw))
    if FIELDS.sub("", raw).strip():
        raise ValueError("Unknown checklist metadata shape")
    keys = [f.group(1) for f in fields]
    if len(set(keys)) != len(keys) or not {"id", "name"}.issubset(keys):
        raise ValueError("Unknown checklist metadata fields")
    values = {
        "id": model["id"],
        "name": "Equipamentos - " + model["group"] + " - " + model["name"],
        "description": "Inspeção visual e documental de campo; adaptar ao manual, PGR e condições reais. Não autoriza operação nem substitui inspeção legal.",
        "subtitle": "Inspeção visual e documental de campo",
        "reference": model["reference"],
        "category": model["group"],
        "group": "Equipamentos - " + model["group"],
        "sector": "Equipamentos - " + model["group"],
        "segment": "Equipamentos - " + model["group"],
        "area": model["group"],
        "industry": "Equipamentos",
    }
    if any(k not in values for k in keys):
        raise ValueError("Unsupported metadata field: " + ", ".join(k for k in keys if k not in values))
    return "ReadyChecklistDefinition(\n" + "".join("      " + k + ": " + dart(values[k]) + ",\n" for k in keys)

def transform(source, catalog):
    validate(catalog)
    originals = list(blocks(source))
    if not originals or len({b[0] for b in originals}) != len(originals):
        raise ValueError("Original library missing or duplicate IDs")
    # If a definition is formatted differently, stop instead of missing it in audit.
    call_count = len(re.findall(r"ReadyChecklistDefinition\(", source))
    if call_count not in (len(originals), len(originals) + 1):
        raise ValueError("Incomplete original library inventory")
    refs = [b for b in originals if b[0] == REF]
    if len(refs) != 1:
        raise ValueError("Known original template not found")
    reference = refs[0]
    additions, audit = [], []
    for m in catalog:
        # A confirmed sector-level checklist is not a dedicated machine checklist.
        ignored = set(m.get("ignore_overlap_ids", []))
        existing = [b for b in originals if b[0] == m["id"] or (b[0] not in ignored and any(matches(b[1], a) for a in m["aliases"]))]
        sector_overlaps = [b[1] for b in originals if b[0] in ignored and any(matches(b[1], a) for a in m["aliases"])]
        if existing:
            audit.append({"candidate": m["name"], "status": "existing_or_overlap_review", "matches": [b[1] for b in existing]})
            continue
        header = header_for(reference[4], m)
        items = "".join("        ReadyChecklistItem(" + ", ".join(k + ": " + dart(q[k]) for k in ("category", "text", "reference", "priority")) + "),\n" for q in m["items"])
        additions.append(header + "      items: [\n" + items + "      ],\n    )")
        audit.append({"candidate": m["name"], "status": "added", "items": len(m["items"]), "sector_overlaps_preserved": sector_overlaps})
    pos = reference[2]
    indent = source[source.rfind("\n", 0, pos)+1:pos]
    if indent.strip():
        raise ValueError("Unexpected inline constructor prefix")
    updated = source[:pos] + "".join(x + ",\n" + indent for x in additions) + source[pos:]
    after = list(blocks(updated))
    if len(after) != len(originals) + len(additions):
        raise ValueError("Final model count mismatch")
    after_by_id = {b[0]: b[4] for b in after}
    if len(after_by_id) != len(after) or any(after_by_id.get(b[0]) != b[4] for b in originals):
        raise ValueError("Original model changed or duplicated")
    return updated, {"original_models": len(originals), "added_models": len(additions), "final_models": len(after), "models": audit,
                     "original_catalog": [{"id": b[0], "name": b[1]} for b in originals]}

def apply(root, report):
    p = root / "lib/ready_checklists.dart"
    if p.is_symlink():
        raise ValueError("Unexpected symlink")
    original = p.read_text(encoding="utf-8")
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    updated, audit = transform(original, catalog)
    p.write_text(updated, encoding="utf-8", newline="\n")
    report.write_text(json.dumps(audit, ensure_ascii=False, indent=2), encoding="utf-8")
    print("EQUIPMENT_CHECKLIST_AUDIT", json.dumps(audit, ensure_ascii=False))

FIXTURE = """const models = [
    ReadyChecklistDefinition(
      id: 'ready-logistica-recebimento',
      name: 'Recebimento de materiais',
      category: 'Logística',
      description: 'Original',
      items: [
        ReadyChecklistItem(category: 'A', text: 'B', reference: 'NR-11', priority: 'Alta'),
      ],
    ),
    ReadyChecklistDefinition(
      id: 'old-munck',
      name: 'Checklist MUNK',
      category: 'Logística',
      description: 'Original',
      items: [
        ReadyChecklistItem(category: 'A', text: 'B', reference: 'NR-11', priority: 'Alta'),
      ],
    ),
];
"""

class Tests(unittest.TestCase):
    def setUp(self):
        self.catalog = json.loads(CATALOG.read_text(encoding="utf-8"))

    def test_catalog(self):
        validate(self.catalog)
        self.assertEqual(len(self.catalog), 25)
        self.assertEqual(sum(len(m["items"]) for m in self.catalog), 203)

    def test_aliases_and_preservation(self):
        new, audit = transform(FIXTURE, self.catalog)
        self.assertEqual(audit["added_models"], 24)
        self.assertIn("Checklist MUNK", new)
        self.assertNotIn("ready-equip-auditar-munck", new)
        self.assertIn("ready-equip-auditar-empilhadeira", new)
        self.assertEqual(audit["final_models"], 26)

    def test_sector_not_equipment_and_nr12_not_duplicated(self):
        source = FIXTURE.replace(
            "id: 'old-munck',\n      name: 'Checklist MUNK',",
            "id: 'ready-ceramica-patio-barreiro',\n      name: 'Pátio, Barreiro e Pá Carregadeira - Cerâmica',")
        source = source.replace("];", """    ReadyChecklistDefinition(
      id: 'ready-nr12-maquinas',
      name: 'NR-12 - Máquinas e Equipamentos',
      category: 'NR',
      description: 'Original',
      items: [
        ReadyChecklistItem(category: 'A', text: 'B', reference: 'NR-12', priority: 'Alta'),
      ],
    ),
];""")
        updated, audit = transform(source, self.catalog)
        self.assertIn("ready-equip-auditar-pa-carregadeira", updated)
        self.assertIn("ready-ceramica-patio-barreiro", updated)
        self.assertNotIn("ready-equip-auditar-maquinas-industriais", updated)
        loader = next(m for m in audit["models"] if m["candidate"].startswith("Pá carregadeira"))
        self.assertEqual(len(loader["sector_overlaps_preserved"]), 1)
        self.assertEqual(audit["added_models"], 24)

    def test_idempotent(self):
        new, _ = transform(FIXTURE, self.catalog)
        again, audit = transform(new, self.catalog)
        self.assertEqual(again, new)
        self.assertEqual(audit["added_models"], 0)

    def test_unknown_metadata(self):
        with self.assertRaises(ValueError):
            transform(FIXTURE.replace("category: 'Logística',", "unknown: 'x',"), self.catalog)

    def test_duplicate_existing_id(self):
        with self.assertRaises(ValueError):
            transform(FIXTURE.replace("old-munck", REF), self.catalog)

    def test_ambiguous_existing_model_is_preserved(self):
        new, audit = transform(FIXTURE.replace("Checklist MUNK", "Munck e empilhadeira"), self.catalog)
        self.assertEqual(audit["added_models"], 23)
        self.assertIn("Munck e empilhadeira", new)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, nargs="?")
    parser.add_argument("--report", type=Path)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        unittest.main(argv=["self-test"])
    elif args.root and args.report:
        apply(args.root, args.report)
    else:
        parser.error("Use --self-test or ROOT --report FILE")
