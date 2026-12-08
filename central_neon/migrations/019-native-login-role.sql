-- Homologation ONLY. No credentials, NOLOGIN until provisioned by administrator.
CREATE ROLE auditar_sst_native_login NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
GRANT auditar_sst_api TO auditar_sst_native_login WITH INHERIT FALSE, SET TRUE;
GRANT CONNECT ON DATABASE neondb TO auditar_sst_native_login;
