// Emits one atomic statement for the EXISTING QA branch only.
// Verify exact target externally; further fixture, body, ACL and data guards below.
import {readFileSync} from 'node:fs';
const direction=process.argv[2];
if(!['apply','rollback'].includes(direction))throw Error('choose apply or rollback');
const source=readFileSync(new URL(direction==='apply'?'../migrations/20261228-publication-pdf-replacement.sql':'../migrations/20261228-publication-pdf-replacement-rollback.sql',import.meta.url),'utf8')
 .replace(/^BEGIN;\s*/,'').replace(/\s*COMMIT;\s*$/,'');
if(/^\s*BEGIN;/m.test(source))throw Error('unexpected transaction wrapper');
const baseline='d804fbfedab9380e8c2211ec86ada7cf',next='04b9a52c7a8268d3293a462b0d4f05de';
const [before,after]=direction==='apply'?[baseline,next]:[next,baseline];
process.stdout.write(`DO $guard$
DECLARE oid_ regprocedure:='auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text)'::regprocedure;
 old_acl aclitem[]; old_owner oid; old_conf text[]; counts bigint[]; after_counts bigint[];
BEGIN
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id='edc46cd9-3b25-4b80-9a01-21218d7def89' AND id='42593c17-f8a3-44b3-9b17-37b500f5509a' AND legacy_id='qa-20261228-2f7e7695-9632-427a-afb8-0a4fe191af6c' AND status='published') THEN RAISE EXCEPTION 'QA fixture missing'; END IF;
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=oid_) IS DISTINCT FROM '${before}' THEN RAISE EXCEPTION 'unexpected original function'; END IF;
 SELECT proacl,proowner,proconfig INTO STRICT old_acl,old_owner,old_conf FROM pg_proc WHERE oid=oid_ AND prosecdef;
 IF old_conf IS DISTINCT FROM ARRAY['search_path=pg_catalog, auditar_sst'] OR NOT has_function_privilege('auditar_sst_api',oid_,'EXECUTE') OR has_function_privilege('public',oid_,'EXECUTE') THEN RAISE EXCEPTION 'unexpected ACL'; END IF;
 SELECT ARRAY[(SELECT count(*) FROM auditar_sst.companies),(SELECT count(*) FROM auditar_sst.inspections),(SELECT count(*) FROM auditar_sst.private_media_pilot_v1),(SELECT count(*) FROM auditar_sst.r2_shadow_receipts_v1),(SELECT count(*) FROM auditar_sst.portal_media_links_v1),(SELECT count(*) FROM auditar_sst.audit_events)] INTO counts;
 EXECUTE $migration$
${source}
$migration$;
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=oid_ AND md5(prosrc)='${after}' AND prosecdef AND proacl IS NOT DISTINCT FROM old_acl AND proowner=old_owner AND proconfig IS NOT DISTINCT FROM old_conf) THEN RAISE EXCEPTION 'function or ACL mismatch'; END IF;
 SELECT ARRAY[(SELECT count(*) FROM auditar_sst.companies),(SELECT count(*) FROM auditar_sst.inspections),(SELECT count(*) FROM auditar_sst.private_media_pilot_v1),(SELECT count(*) FROM auditar_sst.r2_shadow_receipts_v1),(SELECT count(*) FROM auditar_sst.portal_media_links_v1),(SELECT count(*) FROM auditar_sst.audit_events)] INTO after_counts;
 IF counts IS DISTINCT FROM after_counts THEN RAISE EXCEPTION 'data count changed'; END IF;
END $guard$`);
