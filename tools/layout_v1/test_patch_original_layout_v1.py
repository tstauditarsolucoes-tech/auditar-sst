#!/usr/bin/env python3
"""Local fail-closed tests against the exact original checkpoint (no Flutter required)."""
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile

SCRIPT = Path(__file__).resolve().parents[1] / "patch_original_layout_v1.py"
SCREEN = "lib/screens/routine_hub_screen.dart"
TEST = "test/auditar_routine_layout_v1_test.dart"
ACTION_SCREEN = "lib/screens/create_action_screen.dart"
ACTION_TEST = "test/auditar_action_layout_v1_test.dart"
CHECKLIST_SCREEN = "lib/screens/checklist_items_screen.dart"
CHECKLIST_TEST = "test/auditar_checklist_form_layout_v1_test.dart"
SCREENS = (SCREEN, ACTION_SCREEN, CHECKLIST_SCREEN)
TESTS = (TEST, ACTION_TEST, CHECKLIST_TEST)
SOURCE_SHA = "9896df9b62f98258a37cda9934faaa267b7b289b79c374fd1ae618280d19c29a"

class TestLayoutPatch(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        assert hashlib.sha256(CHECKPOINT.read_bytes()).hexdigest() == SOURCE_SHA
        with ZipFile(CHECKPOINT) as archive:
            cls.sources = {path: archive.read(path) for path in SCREENS}
            cls.source = cls.sources[SCREEN]

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.screen = self.root / SCREEN
        self.screen.parent.mkdir(parents=True)
        for path, content in self.sources.items():
            (self.root / path).write_bytes(content)
        self.test = self.root / TEST
        self.test.parent.mkdir()
        self.other = self.screen.parent / "home_screen.dart"
        self.other.write_bytes(b"untouched home fixture")

    def run_patch(self):
        return subprocess.run([sys.executable, str(SCRIPT), str(self.root)],
                              capture_output=True, text=True)

    def assert_refused(self):
        before = {str(p.relative_to(self.root)): p.read_bytes()
                  for p in self.root.rglob("*") if p.is_file()}
        result = self.run_patch()
        self.assertNotEqual(result.returncode, 0, result.stdout)
        after = {str(p.relative_to(self.root)): p.read_bytes()
                 for p in self.root.rglob("*") if p.is_file()}
        self.assertEqual(before, after)

    def test_exact_checkpoint_and_only_expected_files(self):
        result = self.run_patch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.other.read_bytes(), b"untouched home fixture")
        self.assertEqual({str(p.relative_to(self.root)) for p in self.root.rglob("*") if p.is_file()},
                         set(SCREENS) | set(TESTS) | {"lib/screens/home_screen.dart"})
        old = self.source.decode()
        new = self.screen.read_text()
        # Preserve all state methods, database arguments and route behavior.
        self.assertEqual(old.split("  @override\n  Widget build(BuildContext context)")[0],
                         new.split("  @override\n  Widget build(BuildContext context)")[0])
        self.assertEqual(new.count("onOpen: _open"), 1)
        self.assertEqual(new.count("onTap: () => onOpen(type)"), 1)
        self.assertIn("onRefresh: _load", new)
        for value in ("AGENDA", "DDS", "APR_PT", "INCIDENTE", "EQUIPAMENTO",
                      "agendaToday", "actionsOverdue", "trainingsDue", "newWorkersToTrain",
                      "missingRequiredTrainings", "equipmentDue", "ncVerification"):
            self.assertEqual(new.count(f"'{value}'"), old.count(f"'{value}'"))
        # Exact preservation of all user-visible tool names and descriptions.
        import re
        pattern = r"_tool\(\s*'([^']+)',\s*'([^']+)',\s*'([^']+)',\s*(Icons\.\w+),\s*([^\n]+)"
        self.assertEqual(re.findall(pattern, old), re.findall(pattern, new))
        self.assertEqual(len(re.findall(pattern, new)), 5)
        self.assertIn("AlwaysScrollableScrollPhysics", new)
        self.assertNotIn("TextOverflow.ellipsis", new)

    def test_idempotent(self):
        self.assertEqual(self.run_patch().returncode, 0)
        before = {p: (self.root / p).read_bytes() for p in SCREENS + TESTS}
        again = self.run_patch()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertIn("already applied", again.stdout)
        self.assertEqual(before, {p: (self.root / p).read_bytes() for p in SCREENS + TESTS})

    def test_action_preserves_non_ui_and_callbacks(self):
        self.assertEqual(self.run_patch().returncode, 0)
        old = self.sources[ACTION_SCREEN].decode().replace("\r\n", "\n")
        new = (self.root / ACTION_SCREEN).read_text()
        prefix = old.split("  @override\n  Widget build(BuildContext context)")[0]
        self.assertEqual(new.split("  @override\n  Widget build(BuildContext context)")[0],
                         prefix.replace("import '../models.dart';",
                                 "import '../models.dart';\nimport '../widgets/responsive_wrap.dart';"))
        for label in ("Ação corretiva *", "Local exato / ponto de referência",
                      "Responsável pela ação", "Prioridade", "Baixa", "Média", "Alta", "Crítica",
                      "Definir prazo", "Criar plano de ação", "Salvando..."):
            self.assertEqual(new.count(f"'{label}'"), old.count(f"'{label}'"))
        for callback in ("onPickDate: _pickDate", "onSave: _save",
                         "onPressed: saving ? null : onSave",
                         "if (value != null) setState(() => priority = value);"):
            self.assertEqual(new.count(callback), 1)
        self.assertIn("controller: actionController", new)
        self.assertIn("controller: locationController", new)
        self.assertIn("controller: responsibleController", new)

    def test_checklist_preserves_non_ui_and_actions(self):
        self.assertEqual(self.run_patch().returncode, 0)
        old = self.sources[CHECKLIST_SCREEN].decode()
        new = (self.root / CHECKLIST_SCREEN).read_text()
        # All code other than the dialog content, additional import and new
        # presentation widget is byte-identical: including cancel/save actions,
        # order, validation, writes, bulk limit, duplicate/delete and list UI.
        import re
        def without_dialogs(s):
            return re.sub(r"                  (?:insetPadding:.*?\n                  contentPadding:.*?\n                  )?content: SingleChildScrollView\(.*?                  actions: \[",
                          "                  FORM_CONTENT\n                  actions: [", s,
                          count=2, flags=re.S)
        prefix = new.split("\n/// Reusable presentation for the existing single and bulk question dialogs.")[0]
        prefix = prefix.replace("import '../widgets/responsive_wrap.dart';\n", "")
        self.assertEqual(without_dialogs(prefix).rstrip(), without_dialogs(old).rstrip())
        self.assertEqual(new.count("setDialogState(() => priority = value ?? 'Média');"), 2)
        self.assertEqual(new.count("setDialogState(() => active = value);"), 1)
        for label in ("Pergunta do checklist *", "Uma pergunta por linha *", "Categoria",
                      "Categoria para essas perguntas", "NR / Referência", "Prioridade padrão",
                      "Pergunta ativa", "Desative para esconder a pergunta sem excluí-la."):
            self.assertIn(f"'{label}'", new)
        self.assertIn(".take(100)", new)
        self.assertIn("if (!bulk) ...[", new)

    def test_upgrade_preceding_routine_only_delivery(self):
        self.assertEqual(self.run_patch().returncode, 0)
        routine = {p: (self.root / p).read_bytes() for p in (SCREEN, TEST)}
        for screen, test in ((ACTION_SCREEN, ACTION_TEST), (CHECKLIST_SCREEN, CHECKLIST_TEST)):
            (self.root / screen).write_bytes(self.sources[screen])
            (self.root / test).unlink()
        result = self.run_patch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(routine, {p: (self.root / p).read_bytes() for p in (SCREEN, TEST)})
        self.assertTrue((self.root / ACTION_TEST).is_file())
        self.assertTrue((self.root / CHECKLIST_TEST).is_file())

    def test_form_drift_refused_without_touching_routine(self):
        p = self.root / ACTION_SCREEN
        p.write_bytes(self.sources[ACTION_SCREEN].replace(b"Novo plano de", b"Novo fluxo de"))
        self.assert_refused()

    def test_checklist_duplicate_refused_without_touching_other_screens(self):
        p = self.root / CHECKLIST_SCREEN
        p.write_bytes(self.sources[CHECKLIST_SCREEN] + self.sources[CHECKLIST_SCREEN])
        self.assert_refused()

    def test_new_form_partial_refused(self):
        self.assertEqual(self.run_patch().returncode, 0)
        (self.root / CHECKLIST_SCREEN).write_bytes(self.sources[CHECKLIST_SCREEN])
        (self.root / CHECKLIST_TEST).unlink()
        self.assert_refused()

    def test_form_generated_test_collision_refused(self):
        (self.root / ACTION_TEST).write_bytes(b"existing file")
        self.assert_refused()

    def test_unexpected_original_refused(self):
        self.screen.write_bytes(self.source.replace(b"Rotina SST", b"Rotina mudou"))
        self.assert_refused()

    def test_duplicated_anchor_refused(self):
        self.screen.write_bytes(self.source + self.source)
        self.assert_refused()

    def test_partial_application_refused(self):
        self.assertEqual(self.run_patch().returncode, 0)
        self.test.unlink()
        self.assert_refused()

    def test_altered_generated_test_refused(self):
        self.assertEqual(self.run_patch().returncode, 0)
        self.test.write_bytes(b"edited")
        self.assert_refused()

    def test_test_name_collision_refused(self):
        self.test.write_bytes(b"pre-existing")
        self.assert_refused()

    def test_missing_screen_refused(self):
        self.screen.unlink()
        self.assert_refused()

    def test_windows_line_endings(self):
        self.screen.write_bytes(self.source.replace(b"\n", b"\r\n"))
        result = self.run_patch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.run_patch().returncode, 0)

if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage: python test_patch_original_layout_v1.py SOURCE-CHECKPOINT.zip [-v]")
    CHECKPOINT = Path(sys.argv.pop(1)).resolve()
    unittest.main()
