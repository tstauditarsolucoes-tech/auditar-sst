-- Checks for the review findings CICLO-01..06 and 08 (docs/REVISAO_CHATGPT_CICLO_CIPA_20261229.md).
-- Run after stub.sql in a disposable local PostgreSQL 16 database. The runner
-- applies 20261229-cipa-member-review-fixes.sql first (or not, to watch it fail).
\set ON_ERROR_STOP on
CREATE FUNCTION pg_temp.ok(v boolean,label text) RETURNS void LANGUAGE plpgsql AS $$BEGIN IF v IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END$$;
CREATE FUNCTION pg_temp.expect(q text,code text) RETURNS void LANGUAGE plpgsql AS $$BEGIN
 BEGIN EXECUTE q; EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got % (%) for %',code,SQLSTATE,SQLERRM,q; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,q;
END$$;
CREATE FUNCTION pg_temp.as_(s text) RETURNS void LANGUAGE sql AS $$SELECT set_config('auditar.subject',s,false)$$;
CREATE FUNCTION pg_temp.today() RETURNS date LANGUAGE sql AS $$SELECT (now() AT TIME ZONE 'America/Fortaleza')::date$$;
CREATE FUNCTION pg_temp.ci(mode text,company uuid,p jsonb) RETURNS jsonb LANGUAGE sql AS $$SELECT auditar_sst.cipa_member_invite_v1(mode,company,p)$$;
CREATE FUNCTION pg_temp.inv(e text,w text,m uuid) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('mandateId',m,'email',e,'workerId',w,'role','Titular','representation','Empregados','jobTitle','Operador')$$;
-- The real mandate function, as the technician app calls it.
CREATE FUNCTION pg_temp.md(company uuid,id uuid,est text,title text,s date,e date,st text,base bigint) RETURNS jsonb LANGUAGE sql AS $$
 SELECT auditar_sst.cipa_mandates_v1(company,'save',id,jsonb_build_object('baseVersion',base::text,'establishmentKey',est,'title',title,
  'startsOn',s::text,'endsOn',e::text,'status',st,'notes',''))$$;
-- What the server does for "Encerrar mandato": save it ended today, then sync, in one transaction.
CREATE FUNCTION pg_temp.end_md(company uuid,mid uuid) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE x auditar_sst.cipa_mandates_v1%ROWTYPE; BEGIN
 SELECT * INTO x FROM auditar_sst.cipa_mandates_v1 WHERE company_id=company AND id=mid;
 PERFORM pg_temp.md(company,mid,x.establishment_key,x.title,x.starts_on,least(x.ends_on,pg_temp.today()),'ended',x.revision);
 RETURN auditar_sst.cipa_member_invite_v1('sync',company,jsonb_build_object('mandateId',mid));
END$$;
CREATE FUNCTION pg_temp.provider(id uuid,e text) RETURNS void LANGUAGE sql AS $$
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(id,'Pessoa fictícia',e,true,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password) VALUES('qa-'||id,'credential',id,'synthetic-non-secret')$$;
CREATE FUNCTION pg_temp.join_(id uuid,e text) RETURNS jsonb LANGUAGE plpgsql AS $$BEGIN
 PERFORM pg_temp.provider(id,e); PERFORM pg_temp.as_(id::text);
 RETURN auditar_sst.cipa_member_invite_v1('accept',NULL,NULL);
END$$;
CREATE FUNCTION pg_temp.scope_mandate(id uuid) RETURNS text LANGUAGE plpgsql AS $$BEGIN
 PERFORM pg_temp.as_(id::text);
 RETURN (auditar_sst.cipa_member_scope()).mandate_id::text;
 EXCEPTION WHEN OTHERS THEN RETURN 'erro '||SQLSTATE;
END$$;
CREATE FUNCTION pg_temp.access(company uuid,mandate uuid,e text) RETURNS text LANGUAGE sql AS $$
 SELECT x->>'access' FROM jsonb_array_elements(auditar_sst.cipa_member_invite_v1('list',company,jsonb_build_object('mandateId',mandate))->'invites') x WHERE x->>'email'=e$$;
CREATE FUNCTION pg_temp.invite_status(e text,m uuid) RETURNS text LANGUAGE sql AS $$
 SELECT string_agg(status,',' ORDER BY created_at) FROM auditar_sst.cipa_member_invites_v1 WHERE email=e AND mandate_id=m$$;

\set A '11111111-1111-4111-8111-111111111111'
\set B '22222222-2222-4222-8222-222222222222'
\set T1 'dddddddd-0000-4000-8000-0000000000d1'
\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'

-- CICLO-02. The same mandate UUID in two companies: sync reads only its own company.
-- Company B's row comes first on disk, so a sync without the company filter would read it.
\set MX '7a000000-0000-4000-8000-0000000000aa'
INSERT INTO auditar_sst.cipa_mandates_v1(company_id,id,establishment_key,title,starts_on,ends_on,status,revision,updated_by)
VALUES(:'B',:'MX','bx','Mandato B',pg_temp.today()-100,pg_temp.today()-1,'ended',1,'00000000-0000-4000-8000-0000000000aa'),
      (:'A',:'MX','ax','Mandato A',pg_temp.today()-10,pg_temp.today()+300,'active',1,'00000000-0000-4000-8000-0000000000d1');
INSERT INTO auditar_sst.cipa_member_links(company_id,identity_id,mandate_id,mandate_title,cipa_role,starts_on,ends_on,active) VALUES
 (:'A','00000000-0000-4000-8000-0000000000c1',:'MX','Mandato A','Titular',pg_temp.today()-10,pg_temp.today()+300,true),
 (:'B','00000000-0000-4000-8000-0000000000c3',:'MX','Mandato B','Titular',pg_temp.today()-100,pg_temp.today()+50,true);
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ci('sync',:'A',jsonb_build_object('mandateId',:'MX'));
SELECT pg_temp.ok((SELECT active AND ends_on=pg_temp.today()+300 FROM auditar_sst.cipa_member_links WHERE company_id=:'A' AND mandate_id=:'MX'),'CICLO-02: sync of A keeps A by its own mandate');
SELECT pg_temp.ok((SELECT ends_on=pg_temp.today()+50 FROM auditar_sst.cipa_member_links WHERE company_id=:'B' AND mandate_id=:'MX'),'CICLO-02: sync of A leaves B alone');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.ci('sync',:'B',jsonb_build_object('mandateId',:'MX'));
SELECT pg_temp.ok((SELECT ends_on=pg_temp.today()-1 FROM auditar_sst.cipa_member_links WHERE company_id=:'B' AND mandate_id=:'MX')
 AND (SELECT active AND ends_on=pg_temp.today()+300 FROM auditar_sst.cipa_member_links WHERE company_id=:'A' AND mandate_id=:'MX'),'CICLO-02: sync of B closes B only');

-- CICLO-01 (defense). The member area needs the mandate active and in force, not only the link.
\set M2 '7a000000-0000-4000-8000-000000000002'
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M2','e2','Mandato 2',pg_temp.today()-5,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('s1@qa.test','case-11',:'M2'));
SELECT pg_temp.join_('eeeeeeee-0000-4000-8000-000000000011','s1@qa.test');
SELECT pg_temp.ok(pg_temp.scope_mandate('eeeeeeee-0000-4000-8000-000000000011')=:'M2','CICLO-01: member area open in force');
-- What a lost race leaves behind: the mandate ended while the link stayed active.
UPDATE auditar_sst.cipa_mandates_v1 SET status='ended' WHERE company_id=:'A' AND id=:'M2';
SELECT pg_temp.ok(pg_temp.scope_mandate('eeeeeeee-0000-4000-8000-000000000011')='erro 42501','CICLO-01: ended mandate closes the member area even with an active link');

-- CICLO-03. Ending a mandate closes its pending invitations; the next mandate can invite again.
\set M3 '7a000000-0000-4000-8000-000000000003'
\set M4 '7a000000-0000-4000-8000-000000000004'
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M3','e3','Mandato 3',pg_temp.today()-5,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('p3@qa.test','case-12',:'M3'));
SELECT pg_temp.end_md(:'A',:'M3');
SELECT pg_temp.ok(pg_temp.invite_status('p3@qa.test',:'M3')='cancelled','CICLO-03: pending invitation closed with its mandate');
SELECT pg_temp.md(:'A',:'M4','e3','Mandato 4',pg_temp.today(),pg_temp.today()+364,'active',0);
SELECT pg_temp.ok(pg_temp.ci('save',:'A',pg_temp.inv('p3@qa.test','case-12',:'M4'))->>'status'='pending','CICLO-03: same person invited to the next mandate');
SELECT pg_temp.ok(pg_temp.join_('eeeeeeee-0000-4000-8000-000000000012','p3@qa.test')->>'accepted'='true'
 AND pg_temp.scope_mandate('eeeeeeee-0000-4000-8000-000000000012')=:'M4','CICLO-03: acceptance lands in the next mandate');
-- A mandate closed some other way (no sync) is cleaned when the person is invited again.
\set M5 '7a000000-0000-4000-8000-000000000005'
\set M6 '7a000000-0000-4000-8000-000000000006'
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M5','e5','Mandato 5',pg_temp.today()-5,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('p5@qa.test','case-13',:'M5'));
UPDATE auditar_sst.cipa_mandates_v1 SET status='ended',ends_on=pg_temp.today() WHERE company_id=:'A' AND id=:'M5';
SELECT pg_temp.md(:'A',:'M6','e5','Mandato 6',pg_temp.today(),pg_temp.today()+364,'active',0);
SELECT pg_temp.ok(pg_temp.ci('save',:'A',pg_temp.inv('p5@qa.test','case-13',:'M6'))->>'status'='pending','CICLO-03: stale invitation of a closed mandate does not block');
SELECT pg_temp.ok(pg_temp.invite_status('p5@qa.test',:'M5')='cancelled','CICLO-03: stale invitation kept as cancelled history');
-- The e-mail is free for a client invitation once the mandate is closed.
\set M7 '7a000000-0000-4000-8000-000000000007'
SELECT pg_temp.md(:'A',:'M7','e7','Mandato 7',pg_temp.today()-5,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('p7@qa.test','case-14',:'M7'));
SELECT pg_temp.end_md(:'A',:'M7');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.ok(auditar_sst.original_client_invite_v1('save',NULL,jsonb_build_object('email','p7@qa.test','name','Cliente fictício','companyId',:'A','active',true,
 'permissions','{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":false,"tratativas":false}'::jsonb))->>'status'='pending',
 'CICLO-03: client invitation free after the mandate closed');

-- CICLO-05. The CIPA first-access lookup refuses an e-mail that also has a live client or director invitation.
SELECT pg_temp.as_(:'ADM');
SELECT auditar_sst.original_client_invite_v1('save',NULL,jsonb_build_object('email','amb8@qa.test','name','Cliente fictício','companyId',:'A','active',true,
 'permissions','{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":false,"tratativas":false}'::jsonb));
INSERT INTO auditar_sst.cipa_member_invites_v1(company_id,mandate_id,email,worker_id,cipa_role,representation,requested_by)
VALUES(:'A','5a000000-0000-4000-8000-000000000001','amb8@qa.test','case-15','Titular','Empregados','00000000-0000-4000-8000-0000000000d1');
INSERT INTO auditar_sst.original_director_access_v1(email,display_name,scope,status,created_by,expires_at)
VALUES('amb9@qa.test','Diretor fictício','["u"]','pending','00000000-0000-4000-8000-0000000000aa',now()+interval '1 day');
INSERT INTO auditar_sst.cipa_member_invites_v1(company_id,mandate_id,email,worker_id,cipa_role,representation,requested_by)
VALUES(:'A','5a000000-0000-4000-8000-000000000001','amb9@qa.test','case-16','Titular','Empregados','00000000-0000-4000-8000-0000000000d1');
SELECT auditar_sst.original_client_invite_v1('save',NULL,jsonb_build_object('email','old10@qa.test','name','Cliente fictício','companyId',:'A','active',true,
 'permissions','{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":false,"tratativas":false}'::jsonb));
UPDATE auditar_sst.original_client_invites_v1 SET expires_at=now()-interval '1 minute' WHERE email='old10@qa.test';
INSERT INTO auditar_sst.cipa_member_invites_v1(company_id,mandate_id,email,worker_id,cipa_role,representation,requested_by)
VALUES(:'A','5a000000-0000-4000-8000-000000000001','old10@qa.test','case-17','Titular','Empregados','00000000-0000-4000-8000-0000000000d1');
SELECT pg_temp.as_('');
SELECT pg_temp.ok(pg_temp.ci('pending',NULL,'{"email":"amb8@qa.test"}')->>'available'='false','CICLO-05: live client invitation hides the CIPA one');
SELECT pg_temp.ok(pg_temp.ci('pending',NULL,'{"email":"amb9@qa.test"}')->>'available'='false','CICLO-05: live director invitation hides the CIPA one');
SELECT pg_temp.ok(pg_temp.ci('pending',NULL,'{"email":"old10@qa.test"}')->>'available'='true','CICLO-05: expired client invitation does not hide it');

-- CICLO-06. A mandate title the mandate function accepts (up to 300) also works for invitations;
-- the member area keeps the first 200 characters and follows a renamed mandate.
\set M8 '7a000000-0000-4000-8000-000000000008'
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M8','e8','Mandato '||repeat('x',242),pg_temp.today()-5,pg_temp.today()+300,'active',0);
SELECT pg_temp.ok(pg_temp.ci('save',:'A',pg_temp.inv('t11@qa.test','case-18',:'M8'))->>'status'='pending','CICLO-06: long mandate title accepted for invitations');
SELECT pg_temp.ok(pg_temp.join_('eeeeeeee-0000-4000-8000-000000000018','t11@qa.test')->>'accepted'='true','CICLO-06: long mandate title accepted at first access');
SELECT pg_temp.ok((SELECT mandate_title='Mandato '||repeat('x',192) FROM auditar_sst.cipa_member_links WHERE company_id=:'A' AND mandate_id=:'M8'),'CICLO-06: member area keeps the first 200 characters');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M8','e8','Mandato renomeado',pg_temp.today()-5,pg_temp.today()+300,'active',1);
SELECT pg_temp.ci('sync',:'A',jsonb_build_object('mandateId',:'M8'));
SELECT pg_temp.ok((SELECT mandate_title='Mandato renomeado' FROM auditar_sst.cipa_member_links WHERE company_id=:'A' AND mandate_id=:'M8'),'CICLO-06: renamed mandate reaches the member area');

-- CICLO-08. The list tells "ended with the mandate" apart from "ended by the technician".
\set M9 '7a000000-0000-4000-8000-000000000009'
\set M10 '7a000000-0000-4000-8000-000000000010'
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M9','e9','Mandato 9',pg_temp.today(),pg_temp.today()+364,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('l12@qa.test','case-19',:'M9'));
SELECT pg_temp.join_('eeeeeeee-0000-4000-8000-000000000019','l12@qa.test');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.end_md(:'A',:'M9');
SELECT pg_temp.ok(pg_temp.access(:'A',:'M9','l12@qa.test')='ended','CICLO-08: mandate ended on its first day shows ended, not revoked');
SELECT pg_temp.md(:'A',:'M10','e10','Mandato 10',pg_temp.today()-10,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('l13@qa.test','case-20',:'M10'));
SELECT pg_temp.ci('save',:'A',pg_temp.inv('l14@qa.test','case-21',:'M10'));
SELECT pg_temp.join_('eeeeeeee-0000-4000-8000-000000000020','l13@qa.test');
SELECT pg_temp.join_('eeeeeeee-0000-4000-8000-000000000021','l14@qa.test');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ci('revoke',:'A',jsonb_build_object('mandateId',:'M10','id',(SELECT id FROM auditar_sst.cipa_member_invites_v1 WHERE email='l13@qa.test')));
SELECT pg_temp.ok(pg_temp.access(:'A',:'M10','l13@qa.test')='revoked' AND pg_temp.access(:'A',:'M10','l14@qa.test')='active','CICLO-08: revoked and active before the end');
SELECT pg_temp.end_md(:'A',:'M10');
SELECT pg_temp.ok(pg_temp.access(:'A',:'M10','l13@qa.test')='revoked' AND pg_temp.access(:'A',:'M10','l14@qa.test')='ended','CICLO-08: after the end, revoked stays revoked and the others ended');
-- A mandate closed without sync: the list follows the mandate, as the member area does.
\set M11 '7a000000-0000-4000-8000-000000000011'
SELECT pg_temp.md(:'A',:'M11','e11','Mandato 11',pg_temp.today()-10,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('l15@qa.test','case-22',:'M11'));
SELECT pg_temp.join_('eeeeeeee-0000-4000-8000-000000000022','l15@qa.test');
SELECT pg_temp.as_(:'T1');
UPDATE auditar_sst.cipa_mandates_v1 SET status='ended' WHERE company_id=:'A' AND id=:'M11';
SELECT pg_temp.ok(pg_temp.access(:'A',:'M11','l15@qa.test')='ended','CICLO-08: list follows an ended mandate');

-- Renewal into a mandate with a long title: the member of M2 (ended above without sync,
-- link still active) is reconducted into M12 of the same establishment.
\set M12 '7a000000-0000-4000-8000-000000000012'
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M12','e2','Renovado '||repeat('y',250),pg_temp.today(),pg_temp.today()+364,'active',0);
SELECT pg_temp.ok(pg_temp.ci('save',:'A',pg_temp.inv('s1@qa.test','case-11',:'M12'))->>'renewed'='true','CICLO-06: renewal into a long-titled mandate');
SELECT pg_temp.ok((SELECT mandate_title='Renovado '||repeat('y',191) FROM auditar_sst.cipa_member_links WHERE company_id=:'A' AND mandate_id=:'M12'),'CICLO-06: renewal keeps the first 200 characters');
SELECT pg_temp.ok(pg_temp.scope_mandate('eeeeeeee-0000-4000-8000-000000000011')=:'M12','CICLO-01: reconducted member area on the new mandate');

-- A mandate still "active" whose period is over (shortened without sync): no member area and
-- the list says ended; with sync, its pending invitations close too.
\set M13 '7a000000-0000-4000-8000-000000000013'
\set M14 '7a000000-0000-4000-8000-000000000014'
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M13','e13','Mandato 13',pg_temp.today()-30,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('l23@qa.test','case-23',:'M13'));
SELECT pg_temp.join_('eeeeeeee-0000-4000-8000-000000000023','l23@qa.test');
UPDATE auditar_sst.cipa_mandates_v1 SET ends_on=pg_temp.today()-1 WHERE company_id=:'A' AND id=:'M13';
SELECT pg_temp.ok(pg_temp.scope_mandate('eeeeeeee-0000-4000-8000-000000000023')='erro 42501','CICLO-01: mandate period over closes the member area');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ok(pg_temp.access(:'A',:'M13','l23@qa.test')='ended','CICLO-08: list follows a mandate whose period is over');
SELECT pg_temp.md(:'A',:'M14','e14','Mandato 14',pg_temp.today()-30,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('p24@qa.test','case-24',:'M14'));
SELECT pg_temp.md(:'A',:'M14','e14','Mandato 14',pg_temp.today()-30,pg_temp.today()-1,'active',1);
SELECT pg_temp.ci('sync',:'A',jsonb_build_object('mandateId',:'M14'));
SELECT pg_temp.ok(pg_temp.invite_status('p24@qa.test',:'M14')='cancelled','CICLO-03: sync closes the pending invitations of a mandate whose period is over');
-- A mandate whose start moved to later (no sync yet): the list says scheduled, no member area.
\set M15 '7a000000-0000-4000-8000-000000000015'
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.md(:'A',:'M15','e15','Mandato 15',pg_temp.today()-10,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('l26@qa.test','case-26',:'M15'));
SELECT pg_temp.join_('eeeeeeee-0000-4000-8000-000000000026','l26@qa.test');
UPDATE auditar_sst.cipa_mandates_v1 SET starts_on=pg_temp.today()+5 WHERE company_id=:'A' AND id=:'M15';
SELECT pg_temp.ok(pg_temp.scope_mandate('eeeeeeee-0000-4000-8000-000000000026')='erro 42501','CICLO-01: mandate not started closes the member area');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ok(pg_temp.access(:'A',:'M15','l26@qa.test')='scheduled','CICLO-08: list says scheduled when the mandate starts later');
-- A pending invitation of a mandate whose period is over (still "active", no sync) does not
-- block the same person in another mandate.
\set M16 '7a000000-0000-4000-8000-000000000016'
\set M17 '7a000000-0000-4000-8000-000000000017'
SELECT pg_temp.md(:'A',:'M16','e16','Mandato 16',pg_temp.today()-30,pg_temp.today()+300,'active',0);
SELECT pg_temp.ci('save',:'A',pg_temp.inv('p25@qa.test','case-25',:'M16'));
UPDATE auditar_sst.cipa_mandates_v1 SET ends_on=pg_temp.today()-1 WHERE company_id=:'A' AND id=:'M16';
SELECT pg_temp.md(:'A',:'M17','e17','Mandato 17',pg_temp.today(),pg_temp.today()+364,'active',0);
SELECT pg_temp.ok(pg_temp.ci('save',:'A',pg_temp.inv('p25@qa.test','case-25',:'M17'))->>'status'='pending','CICLO-03: invitation of a mandate whose period is over does not block');
SELECT pg_temp.ok(pg_temp.invite_status('p25@qa.test',:'M16')='cancelled','CICLO-03: that invitation kept as cancelled history');
-- Each closing is audited with its reason.
SELECT pg_temp.ok((SELECT count(*)=1 FROM auditar_sst.audit_events ev JOIN auditar_sst.cipa_member_invites_v1 i ON i.id=ev.entity_id
 WHERE i.email='p3@qa.test' AND i.mandate_id=:'M3' AND ev.event_type='cipa_member_invite_cancelled' AND ev.metadata->>'reason'='mandate_closed'),'CICLO-03: closing audited');
\echo review checks PASS
