#!/bin/sh
# Organizations and memberships through the admin API (the realm import
# carries users, clients and scopes). Idempotent enough for a demo.
set -eu
KC=http://localhost:8180
R=mesh7-demo
i=0; until curl -fs localhost:9188/health/ready >/dev/null 2>&1; do i=$((i+1)); [ $i -gt 120 ] && { echo "keycloak not ready"; exit 1; }; sleep 1; done
TOKEN=$(curl -fs -d client_id=admin-cli -d username=admin -d password=admin -d grant_type=password \
  $KC/realms/master/protocol/openid-connect/token | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])')
api() { curl -fs -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" "$@"; }

org_id() { api "$KC/admin/realms/$R/organizations?search=$1&exact=true" | python3 -c 'import sys,json;d=json.load(sys.stdin);print(d[0]["id"] if d else "")'; }
user_id() { api "$KC/admin/realms/$R/users?username=$1&exact=true" | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["id"])'; }

make_org() { # name domain members...
  name=$1; domain=$2; shift 2
  [ -n "$(org_id "$name")" ] || api -X POST "$KC/admin/realms/$R/organizations" \
      -d "{\"name\":\"$name\",\"alias\":\"$name\",\"enabled\":true,\"domains\":[{\"name\":\"$domain\"}]}"
  oid=$(org_id "$name")
  for u in "$@"; do
    api -X POST "$KC/admin/realms/$R/organizations/$oid/members" -d "\"$(user_id "$u")\"" 2>/dev/null || true
  done
  echo "organization $name ($domain): $*"
}
# Client scopes: the CRM scopes Kong will check, and an audience mapper so
# tokens name mesh7 as their audience. Built-in scopes (basic, profile,
# roles, organization) come from Keycloak itself.
CID=$(api "$KC/admin/realms/$R/clients?clientId=sales-assistant" | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["id"])')
scope_id() { api "$KC/admin/realms/$R/client-scopes" | python3 -c "import sys,json;print(next((s['id'] for s in json.load(sys.stdin) if s['name']=='$1'),''))"; }
make_scope() { # name include_in_scope
  [ -n "$(scope_id "$1")" ] || api -X POST "$KC/admin/realms/$R/client-scopes" \
    -d "{\"name\":\"$1\",\"protocol\":\"openid-connect\",\"attributes\":{\"include.in.token.scope\":\"$2\",\"display.on.consent.screen\":\"false\"}}"
  scope_id "$1"
}
READ=$(make_scope crm:read true); WRITE=$(make_scope crm:write true); AUD=$(make_scope mesh7-audience false)
api "$KC/admin/realms/$R/client-scopes/$AUD/protocol-mappers/models" | grep -q aud-mesh7 || \
  api -X POST "$KC/admin/realms/$R/client-scopes/$AUD/protocol-mappers/models" -d '{"name":"aud-mesh7","protocol":"openid-connect","protocolMapper":"oidc-audience-mapper","config":{"included.custom.audience":"mesh7","access.token.claim":"true","id.token.claim":"false"}}'
api -X PUT "$KC/admin/realms/$R/clients/$CID/optional-client-scopes/$READ"
api -X PUT "$KC/admin/realms/$R/clients/$CID/optional-client-scopes/$WRITE"
api -X PUT "$KC/admin/realms/$R/clients/$CID/default-client-scopes/$AUD"
ORG=$(scope_id organization)
[ -n "$ORG" ] && api -X PUT "$KC/admin/realms/$R/clients/$CID/default-client-scopes/$ORG"
echo "scopes: crm:read crm:write (optional), mesh7-audience${ORG:+, organization} (default) on sales-assistant"

# Delegation: crm:write reaches a token only for a user holding crm-writer.
# Keycloak intersects what the agent may ask (client scopes), what the user
# may delegate (roles mapped to scopes) and what is requested (scope param).
api -X POST "$KC/admin/realms/$R/roles" -d '{"name":"crm-writer","description":"May delegate CRM writes to an agent"}' 2>/dev/null || true
ROLE=$(api "$KC/admin/realms/$R/roles/crm-writer")
api -X POST "$KC/admin/realms/$R/client-scopes/$WRITE/scope-mappings/realm" -d "[$ROLE]"
api -X POST "$KC/admin/realms/$R/users/$(user_id bob)/role-mappings/realm" -d "[$ROLE]"
echo "delegation: crm:write requires role crm-writer (bob has it, alice does not)"

make_org offroad offroad.example alice bob
make_org velens velens.example carol
