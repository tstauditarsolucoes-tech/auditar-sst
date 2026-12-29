// Local structural checks; PostgreSQL behavior is covered by checks.sql.
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const get=p=>readFileSync(new URL('../../central_neon/migrations/'+p,import.meta.url),'utf8');
const old=get('20261228-original-client-invite.sql'),f=get('20261229-client-invite-conflicts.sql'),r=get('20261229-client-invite-conflicts-rollback.sql');
const body=s=>s.match(/AS \$function\$([\s\S]*?)\$function\$;/)[1];
const md5=s=>createHash('md5').update(body(s)).digest('hex');
test('client-only migration preserves prior function and reverses byte-for-byte',()=>{
 for(const s of [f,r]){
  assert.equal((s.match(/CREATE OR REPLACE FUNCTION /g)||[]).length,1);
  assert.match(s,/CREATE OR REPLACE FUNCTION auditar_sst\.original_client_invite_v1\(p_mode text, p_id uuid, p_payload jsonb\)/);
  assert.match(s,/SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'/);
  assert.match(s,/REVOKE ALL ON FUNCTION auditar_sst\.original_client_invite_v1\(text,uuid,jsonb\) FROM PUBLIC/);
  assert.match(s,/GRANT EXECUTE ON FUNCTION auditar_sst\.original_client_invite_v1\(text,uuid,jsonb\) TO auditar_sst_api/);
  assert.doesNotMatch(s,/CREATE TABLE|CREATE INDEX|DROP TABLE|DELETE FROM|UPDATE auditar_sst\.(?:cipa_member_invites_v1|original_director_access_v1)/i);
  assert.ok(s.includes(md5(old))&&s.includes(md5(f)));
 }
 assert.equal(body(r),body(old));
});
test('client save takes shared lock before scope checks and never cancels a live invite',()=>{
 const save=body(f).slice(body(f).indexOf('-- save: a new or pending invitation.'));
 assert.ok(save.indexOf('pg_advisory_xact_lock(471902603)')<save.indexOf('original_registration_lock_scope_v1'));
 for(const table of ['cipa_member_invites_v1','original_director_access_v1'])assert.ok(save.includes("FROM auditar_sst."+table+" x WHERE x.email=e AND x.status='pending' AND x.expires_at>now()"));
 assert.match(save,/IF r\.expires_at<=now\(\) THEN[\s\S]*?r\.id:=NULL;/);
 assert.match(save,/UPDATE auditar_sst\.original_client_invites_v1 SET status='cancelled',updated_at=now\(\)\s+WHERE email=e AND status='pending' AND expires_at<=now\(\)/);
 assert.match(save,/INSERT INTO auditar_sst\.original_client_invites_v1\(email,display_name,company_id,permissions,active,requested_by\)/);
});
