#!/usr/bin/env bash
# Copy the public key of the mesh7-demo realm into kong.yml. Keycloak creates a new key when the
# realm is imported into an empty volume, and the free jwt plugin of Kong has no JWKS: run this
# after ../keycloak/setup.sh, before `docker compose up` (or `docker compose restart` after it).
set -euo pipefail
cd "$(dirname "$0")"
key="$(curl -fs http://localhost:8180/realms/mesh7-demo | python3 -c 'import json,sys; print(json.load(sys.stdin)["public_key"])')"
python3 - "$key" <<'PY'
import re, sys, textwrap
key = sys.argv[1]
body = "\n".join("          " + l for l in textwrap.wrap(key, 64))
pem = "          -----BEGIN PUBLIC KEY-----\n" + body + "\n          -----END PUBLIC KEY-----"
s = open("kong.yml").read()
s2, n = re.subn(r"          -----BEGIN PUBLIC KEY-----\n.*?\n          -----END PUBLIC KEY-----", pem, s, flags=re.S)
if n != 1:
    sys.exit("kong.yml: public key block not found")
open("kong.yml", "w").write(s2)
print("kong.yml: realm key written" + ("" if s2 != s else " (unchanged)"))
PY
