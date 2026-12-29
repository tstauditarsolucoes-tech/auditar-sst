"""Run against the same pinned original source ZIP as layout tests."""
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
from zipfile import ZipFile
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from patch_technician_legacy_fly_v1 import patch_worksite_and_groups
FILES = ['lib/services/worksite_followup_cloud_service.dart','lib/widgets/company_organization.dart']
SHA='9896df9b62f98258a37cda9934faaa267b7b289b79c374fd1ae618280d19c29a'

class Contract(unittest.TestCase):
    def test_patch_uses_signed_session_only_in_new_central(self):
        self.assertEqual(hashlib.sha256(ZIP.read_bytes()).hexdigest(),SHA)
        with tempfile.TemporaryDirectory() as d, ZipFile(ZIP) as z:
            root=Path(d)
            for f in FILES:
                z.extract(f,root)
            patch_worksite_and_groups(root/'lib')
            for f in FILES:
                text=(root/f).read_text()
                self.assertIn('neonOriginalQa',text)
                self.assertIn("NeonOriginalSession.auth?.origin.toString() ?? ''",text)
                self.assertIn("'management_panel_endpoint'",text)
                self.assertEqual(text.count('show neonOriginalQa, NeonOriginalSession;'),1)
            with self.assertRaises(SystemExit):
                patch_worksite_and_groups(root/'lib')

if __name__=='__main__':
    ZIP=Path(sys.argv.pop(1))
    unittest.main()
