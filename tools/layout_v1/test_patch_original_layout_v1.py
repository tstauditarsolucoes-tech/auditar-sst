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
SOURCE_SHA = "9896df9b62f98258a37cda9934faaa267b7b289b79c374fd1ae618280d19c29a"

class TestLayoutPatch(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        assert hashlib.sha256(CHECKPOINT.read_bytes()).hexdigest() == SOURCE_SHA
        with ZipFile(CHECKPOINT) as archive:
            cls.source = archive.read(SCREEN)

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.screen = self.root / SCREEN
        self.screen.parent.mkdir(parents=True)
        self.screen.write_bytes(self.source)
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
                         {SCREEN, TEST, "lib/screens/home_screen.dart"})
        old = self.source.decode()
        new = self.screen.read_text()
        # Preserve all state methods, database arguments and route behavior.
        self.assertEqual(old.split("  @override\n  Widget build(BuildContext context)")[0],
                         new.replace("import 'package:flutter/foundation.dart' show kIsWeb;\n", "").split("  @override\n  Widget build(BuildContext context)")[0])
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
        self.assertIn("this.web = kIsWeb", new)
        self.assertIn("? [agenda, incident]", new)
        self.assertIn(": [agenda, dds, aprPt, incident, equipment]", new)
        self.assertIn("if (web) ...[", new)
        self.assertIn("initiallyExpanded: false", new)
        self.assertIn("children: [dds, aprPt, equipment]", new)
        self.assertIn("Em campo, use o app Android", new)

    def test_idempotent(self):
        self.assertEqual(self.run_patch().returncode, 0)
        screen, test = self.screen.read_bytes(), self.test.read_bytes()
        again = self.run_patch()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertIn("already applied", again.stdout)
        self.assertEqual(self.screen.read_bytes(), screen)
        self.assertEqual(self.test.read_bytes(), test)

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
