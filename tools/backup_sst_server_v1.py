#!/usr/bin/env python3
"""Encrypted PostgreSQL backup for the existing SST schema. Explicit opt-in.
Does not restore, delete or upload data. Run as a dedicated backup operator.
Requires pg_dump, age and a configured libpq service with certificate validation.
"""
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import sys

def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for part in iter(lambda: f.read(1024 * 1024), b""):
            h.update(part)
    return h.hexdigest()

def backup(env):
    if env.get("SST_BACKUP_ENABLED") != "true" or env.get("SST_ENVIRONMENT") != "homologacao":
        raise RuntimeError("backup_not_enabled")
    service = env.get("SST_BACKUP_PGSERVICE", "")
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,80}", service):
        raise RuntimeError("invalid_service")
    host = env.get("SST_BACKUP_DB_HOST", "")
    if host != "ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech":
        raise RuntimeError("wrong_homologation_host")
    role = env.get("SST_BACKUP_DB_ROLE", "")
    if role != "auditar_sst_backup":
        raise RuntimeError("dedicated_backup_role_required")
    # Explicit conninfo overrides conflicting service settings.
    conninfo = f"service={service} host={host} port=5432 dbname=neondb user={role} sslmode=verify-full connect_timeout=15"
    recipient = env.get("SST_BACKUP_AGE_RECIPIENT", "")
    if not re.fullmatch(r"age1[0-9a-z]{58}", recipient):
        raise RuntimeError("invalid_recipient")
    dest = Path(env["SST_BACKUP_DIR"]).resolve(strict=True)
    if not dest.is_dir():
        raise RuntimeError("invalid_directory")
    if os.name == "posix" and dest.stat().st_mode & 0o077:
        raise RuntimeError("backup_directory_not_private")
    if not shutil.which("pg_dump") or not shutil.which("age"):
        raise RuntimeError("backup_tools_missing")
    # Avoid implicit default database/role or password in arguments.
    child = {k: v for k, v in env.items() if not k.startswith("PG")}
    for k in ("PGSERVICEFILE", "PGPASSFILE", "PGSSLROOTCERT"):
        if env.get(k):
            child[k] = env[k]
    child.update(PGSERVICE=service, PGSSLMODE="verify-full", PGCONNECT_TIMEOUT="15")
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    final = dest / ("auditar-sst-homologacao-" + stamp)
    # Directory rename publishes the ciphertext and manifest together.
    with tempfile.TemporaryDirectory(prefix=".sst-backup-", dir=dest) as td:
        staging = Path(td) / "sealed"
        staging.mkdir(mode=0o700)
        ciphertext = staging / "sst.dump.age"
        dump = subprocess.Popen(
            ["pg_dump", "--format=custom", "--schema=auditar_sst", "--no-password",
             "--lock-wait-timeout=15s", "--dbname", conninfo], stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, env=child)
        try:
            with ciphertext.open("xb") as out:
                if os.name == "posix":
                    os.fchmod(out.fileno(), 0o600)
                enc = subprocess.Popen(["age", "-r", recipient], stdin=dump.stdout,
                                       stdout=out, stderr=subprocess.DEVNULL)
                dump.stdout.close()
                try:
                    enc_status = enc.wait(timeout=1800)
                    dump_status = dump.wait(timeout=30)
                finally:
                    if enc.poll() is None:
                        enc.kill()
                        enc.wait()
                if enc_status != 0 or dump_status != 0:
                    raise RuntimeError("backup_pipeline_failed")
                out.flush()
                os.fsync(out.fileno())
        finally:
            if dump.poll() is None:
                dump.kill()
                dump.wait()
        if ciphertext.stat().st_size < 128:
            raise RuntimeError("invalid_ciphertext")
        manifest = {
            "format": "auditar-sst-encrypted-backup-v1",
            "environment": "homologacao",
            "scope": "auditar_sst",
            "createdAt": dt.datetime.now(dt.timezone.utc).isoformat(),
            "file": ciphertext.name,
            "bytes": ciphertext.stat().st_size,
            "sha256": digest(ciphertext),
            "restorationTested": False,
        }
        with (staging / "manifest.json").open("x", encoding="utf-8") as out:
            if os.name == "posix":
                os.fchmod(out.fileno(), 0o600)
            json.dump(manifest, out, indent=2)
            out.flush()
            os.fsync(out.fileno())
        staging.rename(final)
    return {"ok": True, "bytes": manifest["bytes"], "sha256": manifest["sha256"]}

if __name__ == "__main__":
    try:
        print(json.dumps(backup(os.environ)))
    except Exception:
        # Do not leak connection settings, paths or SQL data.
        print("Auditar SST: backup bloqueado ou falhou.", file=sys.stderr)
        raise SystemExit(1)
