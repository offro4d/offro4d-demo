#!/bin/sh
# ./token.sh alice [crm:read crm:write]  -> prints the access token; DECODE=1 prints its claims
set -eu
U=${1:-alice}; shift || true
SCOPE="openid organization${*:+ $*}"
T=$(curl -fs http://localhost:8180/realms/mesh7-demo/protocol/openid-connect/token \
  -d grant_type=password -d client_id=sales-assistant -d client_secret=sales-assistant-demo-secret \
  -d username="$U" -d password="$U-demo" --data-urlencode "scope=$SCOPE" \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])')
if [ "${DECODE:-}" = 1 ]; then
  echo "$T" | cut -d. -f2 | python3 -c 'import sys,json,base64;s=sys.stdin.read().strip();s+="="*(-len(s)%4);d=json.loads(base64.urlsafe_b64decode(s));print(json.dumps({k:d.get(k) for k in ("iss","aud","azp","sub","preferred_username","organization","scope","realm_access")},indent=1))'
else
  echo "$T"
fi
