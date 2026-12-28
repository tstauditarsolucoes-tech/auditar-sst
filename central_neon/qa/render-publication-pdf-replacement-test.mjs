// Generates a deliberately reverted test only for the isolated QA fixtures.
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL(p,import.meta.url),'utf8');
const body=p=>read(p).replace(/^BEGIN;\s*/,'').replace(/\s*COMMIT;\s*$/,'');
process.stdout.write(read('./publication-pdf-replacement-test.sql.template')
 .replace('-- REPLACEMENT MIGRATION',()=>body('../migrations/20261228-publication-pdf-replacement.sql'))
 .replace('-- REPLACEMENT ROLLBACK',()=>body('../migrations/20261228-publication-pdf-replacement-rollback.sql')));
