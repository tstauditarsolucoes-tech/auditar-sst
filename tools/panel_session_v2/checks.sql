-- Behaviour checks for 20261228-original-panel-session-sliding.sql (local Postgres 16).
CREATE FUNCTION pg_temp.expect(statement text, code text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN EXECUTE statement; EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got % (%) for %',code,SQLSTATE,SQLERRM,statement; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,statement;
END $$;
CREATE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.s(mode text, h text, ttl integer DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.original_panel_session_v1(mode,h,ttl) $$;
CREATE FUNCTION pg_temp.left_min() RETURNS numeric LANGUAGE sql AS $$ SELECT round(extract(epoch FROM expires_at-now())/60) FROM auditar_sst.original_panel_sessions_v1 $$;

\set H '''aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'''

-- Issue: up to 30 minutes for the client.
SELECT set_config('auditar.subject','cccccccc-0000-4000-8000-0000000000c1',false);
SELECT pg_temp.expect($$SELECT pg_temp.s('issue','aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',1801)$$,'22023');
SELECT pg_temp.expect($$SELECT pg_temp.s('issue','aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',0)$$,'22023');
SELECT pg_temp.ok((pg_temp.s('issue',:H,1800)->>'ok')='true','issued');
SELECT pg_temp.ok(pg_temp.left_min()=30,'thirty minutes');
-- Resolution works without an actor and keeps the session when time remains.
SELECT set_config('auditar.subject','',false);
SELECT pg_temp.ok((pg_temp.s('resolve',:H)->>'subject')='cccccccc-0000-4000-8000-0000000000c1','resolved');
UPDATE auditar_sst.original_panel_sessions_v1 SET expires_at=now()+interval '28 minutes';
SELECT pg_temp.s('resolve',:H);
SELECT pg_temp.ok(pg_temp.left_min()=28,'no write when more than 25 minutes remain');
-- Use near the end slides the session to 30 minutes of inactivity.
UPDATE auditar_sst.original_panel_sessions_v1 SET expires_at=now()+interval '2 minutes';
SELECT pg_temp.s('resolve',:H);
SELECT pg_temp.ok(pg_temp.left_min()=30,'slid to thirty minutes');
-- Never beyond 12 hours after login.
UPDATE auditar_sst.original_panel_sessions_v1 SET created_at=now()-interval '11 hours 50 minutes',expires_at=now()+interval '2 minutes';
SELECT pg_temp.s('resolve',:H);
SELECT pg_temp.ok(pg_temp.left_min()=10,'capped at twelve hours');
UPDATE auditar_sst.original_panel_sessions_v1 SET created_at=now()-interval '13 hours',expires_at=now()-interval '1 second';
SELECT pg_temp.expect($$SELECT pg_temp.s('resolve','aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa')$$,'42501');
-- An expired session is not revived, and a deactivated client loses it at once.
UPDATE auditar_sst.original_panel_sessions_v1 SET created_at=now(),expires_at=now()+interval '2 minutes';
UPDATE auditar_sst.identities SET active=false WHERE id='00000000-0000-4000-8000-0000000000c1';
SELECT pg_temp.expect($$SELECT pg_temp.s('resolve','aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa')$$,'42501');
SELECT pg_temp.ok(pg_temp.left_min()=2,'refused resolution does not extend');
UPDATE auditar_sst.identities SET active=true WHERE id='00000000-0000-4000-8000-0000000000c1';
-- Revoke.
SELECT pg_temp.ok((pg_temp.s('revoke',:H)->>'ok')='true','revoked');
SELECT pg_temp.expect($$SELECT pg_temp.s('resolve','aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa')$$,'42501');
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.original_panel_session_v1(text,text,integer)','EXECUTE')
 AND NOT has_function_privilege('public','auditar_sst.original_panel_session_v1(text,text,integer)','EXECUTE'),'grants kept');

SELECT 'panel session checks passed' AS result;
