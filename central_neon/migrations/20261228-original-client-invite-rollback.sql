-- Rollback of 20261228-original-client-invite.sql. Pending invitations are
-- discarded. Client accesses already accepted stay, as ordinary client
-- identities that the existing functions already manage.
BEGIN;
DROP FUNCTION IF EXISTS auditar_sst.original_client_invite_v1(text,uuid,jsonb);
DROP TABLE IF EXISTS auditar_sst.original_client_invites_v1;
COMMIT;
