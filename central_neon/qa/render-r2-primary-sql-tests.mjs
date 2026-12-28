// Emit one transaction-rollback test for the EXISTING isolated QA database.
// Review the emitted SQL before execution. No network calls here.
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL(p,import.meta.url),'utf8');
const migration=read('../migrations/20261228-r2-primary-internal.sql').replace(/^BEGIN;\s*/,'').replace(/\s*COMMIT;\s*$/,'');
const kind=process.argv[2];
if(kind==='flow')process.stdout.write(read('./r2-primary-internal-transaction-test.sql.template').replace('-- INSERT MIGRATION BODY HERE IN TEST HARNESS',()=>migration));
else if(kind==='quota')process.stdout.write(read('./r2-primary-internal-quota-test.sql.template').replace('-- INSERT PRIMARY MIGRATION PREFIX HERE',()=>migration.slice(0,migration.indexOf('CREATE OR REPLACE FUNCTION auditar_sst.private_media_put_v1'))));
else if(kind==='rollback'){
 const downgrade=read('../migrations/20261228-r2-primary-internal-rollback.sql').replace(/^\s*(?:--[^\n]*\n)?BEGIN;\s*/,'').replace(/\s*COMMIT;\s*$/,'');
 if(/^\s*BEGIN;/m.test(downgrade))throw Error('unexpected transaction wrapper');
 process.stdout.write(read('./r2-primary-internal-rollback-test.sql.template')
  .replace('-- INSERT MIGRATION BODY HERE IN TEST HARNESS',()=>migration)
  .replace('-- INSERT DOWNGRADE BODY HERE IN TEST HARNESS',()=>downgrade));
}
else throw Error('choose flow, quota or rollback');
