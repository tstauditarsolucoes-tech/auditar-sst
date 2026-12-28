#!/usr/bin/env python3
"""Local checkpoint/SQLite/target guards. Dart behavior is covered in CI."""
import hashlib
import importlib.util
import re
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path
import shutil

ROOT=Path(sys.argv.pop(1)).resolve()
TOOLS=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('patch',TOOLS/'patch_original_web_auto_publication_v1.py')
patch=importlib.util.module_from_spec(spec);spec.loader.exec_module(patch)
QUEUE=(TOOLS/'web_auto_publication_v1/neon_original_auto_publication_v1.dart').read_text()

class CheckpointTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory()
  self.root=Path(self.tmp.name)
  for name in patch.BASE:
   dest=self.root/name;dest.parent.mkdir(parents=True,exist_ok=True)
   shutil.copyfile(ROOT/name,dest)
  (self.root/'test').mkdir()
 def tearDown(self):self.tmp.cleanup()
 def digest(self):
  return {str(p.relative_to(self.root)):hashlib.sha256(p.read_bytes()).hexdigest() for p in self.root.rglob('*') if p.is_file()}
 def patched(self,name):
  return (self.root/name).read_text()
 def test_exact_assembly_and_no_unexpected_files(self):
  before=self.digest();patch.main(self.root);after=self.digest()
  self.assertEqual(set(after)-set(before),{'lib/neon_pilot/neon_original_auto_publication_v1.dart','test/neon_original_auto_publication_v1_test.dart'})
  self.assertEqual({k for k in before if before[k]!=after[k]},set(patch.BASE))
 def test_wrong_checkpoint_rejected_atomically(self):
  p=self.root/'lib/screens/report_screen.dart';p.write_text(p.read_text()+'\n')
  before=self.digest()
  with self.assertRaises(ValueError):patch.main(self.root)
  self.assertEqual(before,self.digest())
 def test_gate_and_finalization_transaction(self):
  patch.main(self.root)
  s=self.patched('lib/neon_pilot/neon_original_inspection_insert_v1.dart')
  self.assertIn("neonOriginalWebPublication&&neonWebTarget=='homologacao'",s)
  self.assertIn('neonOriginalOrigin==neonWebHomologationOrigin&&neonOriginalEpoch==neonWebHomologationEpoch',s)
  self.assertIn("bool.fromEnvironment('SST_NEON_ORIGINAL_WEB_AUTO_PUBLICATION_QA',defaultValue:false)",s)
  self.assertLess(s.index('count=await originalWrite(tx);'),s.index('enqueueFinalization(tx'))
  self.assertIn("autoPublish&&values['status']=='Finalizada'",s)
  self.assertIn("previousStatus:current.single['status'] as String?",s)
  self.assertIn("if(!selected||previousStatus==null||previousStatus=='Finalizada')return;",QUEUE)
 def test_after_catchup_not_before(self):
  patch.main(self.root)
  s=self.patched('lib/neon_pilot/neon_original_save_bridge_v1.dart')
  self.assertLess(s.index('await pushPending(transport,maxBatches:2)'),s.index('await afterCatchup()'))
  self.assertLess(s.index('await receivePending(transport,limit:100)'),s.index('await afterCatchup()'))
  self.assertIn("received['hasMore']==0&&afterCatchup!=null",s)
  self.assertIn("['neon_pending_v1','neon_batch_v1']",QUEUE)
 def test_ui_opt_out_and_no_auto_sharing(self):
  patch.main(self.root)
  s=self.patched('lib/screens/signature_screen.dart')
  self.assertIn('bool _autoPublicationSelected = true',s)
  self.assertIn('autoPublish: neonOriginalAutoPublication&&!_alreadyFinalized&&_autoPublicationSelected',s)
  self.assertIn('Desmarque para publicar manualmente depois.',s)
  self.assertNotIn('sharePublicationMedia',QUEUE)
  self.assertNotIn('shareMedia(',QUEUE)
  self.assertIn('coordinator.publish(review,confirmed:true)',QUEUE)
 def test_sqlite_schema_unique_scope_rollback_and_state(self):
  db=sqlite3.connect(':memory:')
  ddl=re.search(r"tx.execute\('''\s*(CREATE TABLE IF NOT EXISTS neon_original_auto_publication_v1[\s\S]*?)'''\);",QUEUE).group(1)
  db.execute(ddl); db.execute('CREATE TABLE inspections(id TEXT PRIMARY KEY,status TEXT)')
  db.execute("INSERT INTO inspections VALUES('x','Em andamento')");db.commit()
  db.execute("UPDATE inspections SET status='Finalizada' WHERE id='x'")
  db.execute("INSERT INTO neon_original_auto_publication_v1(scope,record_id,queued_at,state) VALUES('a','x',1,'pending')")
  db.rollback()
  self.assertEqual(db.execute("SELECT status FROM inspections").fetchone()[0],'Em andamento')
  self.assertEqual(db.execute('SELECT count(*) FROM neon_original_auto_publication_v1').fetchone()[0],0)
  for scope in ('a','a','b'):
   db.execute("INSERT OR IGNORE INTO neon_original_auto_publication_v1(scope,record_id,queued_at,state) VALUES(?,'x',1,'pending')",(scope,))
  self.assertEqual(db.execute('SELECT count(*) FROM neon_original_auto_publication_v1').fetchone()[0],2)
  with self.assertRaises(sqlite3.IntegrityError):
   db.execute("UPDATE neon_original_auto_publication_v1 SET state='unknown'")
  db.close()
 def test_no_default_other_platforms(self):
  patch.main(self.root)
  s=self.patched('lib/database.dart')
  self.assertIn('bool autoPublish = false',s)
  s=self.patched('lib/neon_pilot/neon_original_inspection_insert_v1.dart')
  self.assertIn('bool autoPublish=false',s)
  self.assertIn('if(!neonOriginalQa)return originalWrite(db);',s)

if __name__=='__main__':unittest.main()
