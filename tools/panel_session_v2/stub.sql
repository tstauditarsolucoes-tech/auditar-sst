-- Test-only stand-ins for the panel session checks: the invitation stub plus
-- the session table, the archive table and the real login profile function.
\ir ../client_invite_v1/stub.sql
CREATE TABLE auditar_sst.original_panel_archive_v1(company_id uuid PRIMARY KEY, archived boolean NOT NULL DEFAULT false);
CREATE TABLE auditar_sst.original_panel_sessions_v1(token_hash text PRIMARY KEY, identity_id uuid NOT NULL REFERENCES auditar_sst.identities(id), auth_subject text NOT NULL,
 created_at timestamptz DEFAULT now(), expires_at timestamptz NOT NULL);
CREATE FUNCTION auditar_sst.original_client_login_profile_v1(p_email text DEFAULT NULL) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
 SELECT coalesce((SELECT jsonb_build_object('ok',true,'role','cliente','name',i.display_name,'account',i.auth_subject)
 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject
 WHERE i.id=auditar_sst.actor_id() AND i.active AND l.legacy_active AND l.legacy_role='cliente'
 AND u."emailVerified" AND NOT coalesce(u.banned,false) AND (p_email IS NULL OR lower(u.email)=lower(p_email))
 AND EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
 WHERE m.identity_id=i.id AND m.active AND m.role IN ('client','company_admin')
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived))
 ),'{"ok":false}'::jsonb)
$function$;
-- An active, verified client of company A.
INSERT INTO neon_auth."user"(id,email,"emailVerified") VALUES('cccccccc-0000-4000-8000-0000000000c1','cliente@empresa.com',true);
INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES('00000000-0000-4000-8000-0000000000c1','cccccccc-0000-4000-8000-0000000000c1','Cliente A');
INSERT INTO auditar_sst.legacy_user_access VALUES('00000000-0000-4000-8000-0000000000c1','c1','cliente',true,false,'["qa-a"]','{}');
INSERT INTO auditar_sst.memberships VALUES('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000c1','client',true);
