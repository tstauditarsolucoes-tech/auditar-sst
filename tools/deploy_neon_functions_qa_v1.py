#!/usr/bin/env python3
"""Upload the exact verified QA bundle to the existing Neon function.
No DB login or API activation. Run locally; token is never written to disk.
"""
import getpass
import hashlib
import json
import sys
import urllib.request
from pathlib import Path
import secrets
import zipfile

BASE = "https://console.neon.tech/api/v2/projects/plain-lake-39845601/branches/br-noisy-mode-bess53yc/functions/auditarsst"
SHA = "ba1808412ccb4d39c5cfacaa5792ae2941ceb74ff8fc4cbb2107aec65fc49a5b"

def run():
    if len(sys.argv) != 2:
        raise ValueError("Informe o caminho do ZIP verificado.")
    path = Path(sys.argv[1])
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != SHA:
        raise ValueError("Hash diferente do pacote homologado.")
    with zipfile.ZipFile(path) as z:
        if z.namelist() != ["index.mjs"] or z.testzip() is not None:
            raise ValueError("ZIP invalido.")
    if input("Implantar somente homologacao, com API DESATIVADA? Digite SIM: ") != "SIM":
        print("Cancelado.")
        return
    key = getpass.getpass("Chave API Neon (nao cole no chat): ").strip()
    if not key:
        raise ValueError("Chave ausente.")
    auth = {"Authorization": "Bearer " + key, "Accept": "application/json"}
    with urllib.request.urlopen(urllib.request.Request(BASE, headers=auth), timeout=30) as resp:
        current = json.load(resp)
    # Do not replace an unexpected/newer deployment.
    active = current.get("active_deployment") or {}
    latest = current.get("current_deployment") or {}
    if active.get("id") != 1 or latest.get("id") != 1 or active.get("status") != "completed" or latest.get("status") != "completed":
        raise ValueError("Versao atual diferente da esperada; revisar antes de substituir.")
    boundary = "sst-" + secrets.token_hex(24)
    def part(name, value, filename=None, mime=None):
        h = 'Content-Disposition: form-data; name="' + name + '"'
        if filename:
            h += '; filename="' + filename + '"'
        if mime:
            h += "\r\nContent-Type: " + mime
        return ("--"+boundary+"\r\n"+h+"\r\n\r\n").encode()+value+b"\r\n"
    env = {"SST_NEON_FUNCTIONS_ENABLED": "false", "SST_NATIVE_ENABLED": "false", "SST_ENVIRONMENT": "homologacao"}
    body = part("zip", data, "function.zip", "application/zip") + part("runtime", b"nodejs24") + part("environment", json.dumps(env).encode()) + ("--"+boundary+"--\r\n").encode()
    req = urllib.request.Request(BASE+"/deployments", data=body, headers={**auth, "Content-Type":"multipart/form-data; boundary="+boundary}, method="POST")
    with urllib.request.urlopen(req, timeout=90) as resp:
        result = json.load(resp)
    print(json.dumps({"id": result.get("id"), "status": result.get("status")}))
    print("Confira o estado final da implantacao no Neon. API e acesso ao banco continuam desativados.")

if __name__ == "__main__":
    try:
        run()
    except Exception:
        print("Implantacao interrompida. Revise o ZIP, o acesso Neon e o estado atual. Nenhuma chave sera exibida.", file=sys.stderr)
        raise SystemExit(1)
