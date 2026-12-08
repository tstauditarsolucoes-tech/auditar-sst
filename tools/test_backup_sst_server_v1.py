import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import hashlib
import json
from backup_sst_server_v1 import backup

@unittest.skipUnless(os.name == "posix", "POSIX fake executable fixture")
class BackupTests(unittest.TestCase):
    def test_disabled_and_wrong_host(self):
        with self.assertRaisesRegex(RuntimeError, "backup_not_enabled"):
            backup({})
        with self.assertRaisesRegex(RuntimeError, "wrong_homologation_host"):
            backup({"SST_BACKUP_ENABLED":"true","SST_ENVIRONMENT":"homologacao","SST_BACKUP_PGSERVICE":"qa","SST_BACKUP_DB_HOST":"production.example"})

    def test_pipeline_manifest_and_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            dest=root/"backups"
            dest.mkdir(mode=0o700)
            tools=root/"bin"
            tools.mkdir()
            dump=tools/"pg_dump"
            enc=tools/"age"
            dump.write_text("#!/bin/sh\nprintf 'QA-SYNTHETIC-DUMP'\n")
            # Fake encryption for process flow only. No real secrets or database.
            enc.write_text("#!/bin/sh\ncat >/dev/null\nprintf '%0200d' 0\n")
            for p in (dump,enc):
                p.chmod(0o700)
            env={**os.environ,"SST_BACKUP_ENABLED":"true","SST_ENVIRONMENT":"homologacao",
                 "SST_BACKUP_PGSERVICE":"qa","SST_BACKUP_DB_HOST":"ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech",
                 "SST_BACKUP_DB_ROLE":"auditar_sst_backup","SST_BACKUP_AGE_RECIPIENT":"age1"+"a"*58,
                 "SST_BACKUP_DIR":str(dest)}
            with patch.dict(os.environ,{"PATH":str(tools)+":"+os.environ["PATH"]}):
                env["PATH"]=os.environ["PATH"]
                result=backup(env)
                entries=list(dest.iterdir())
                self.assertEqual(len(entries),1)
                data=(entries[0]/"sst.dump.age").read_bytes()
                manifest=json.loads((entries[0]/"manifest.json").read_text())
                self.assertEqual(result["sha256"],hashlib.sha256(data).hexdigest())
                self.assertFalse(manifest["restorationTested"])
                self.assertNotIn(b"QA-SYNTHETIC-DUMP",data)
                dump.write_text("#!/bin/sh\nexit 1\n")
                with self.assertRaisesRegex(RuntimeError,"backup_pipeline_failed"):
                    backup(env)
                self.assertEqual(list(dest.iterdir()),entries)
if __name__=="__main__":
    unittest.main()
