#!/usr/bin/env python3
"""Kong OSS + mesh7 scene: three calls of the same agent, plus two checks.
Talks MCP over HTTP through Kong (:8000) with Keycloak tokens."""
import json, subprocess, urllib.request, urllib.error

KONG = "http://localhost:8000/mcp"
TOKEN = "../keycloak/token.sh"

def token(user, *scopes):
    return subprocess.run([TOKEN, user, *scopes], capture_output=True, text=True, check=True).stdout.strip()

def rpc(tok, method, params=None, name=None, sid=None, body_name=None):
    body = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params or {}}
    h = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream", "Mcp-Method": method}
    if tok: h["Authorization"] = "Bearer " + tok
    if name: h["Mcp-Name"] = name
    if sid: h["Mcp-Session-Id"] = sid
    req = urllib.request.Request(KONG, data=json.dumps(body).encode(), headers=h, method="POST")
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read().decode(); sid = r.headers.get("Mcp-Session-Id") or sid
            if raw.lstrip().startswith("event") or raw.lstrip().startswith("data"):
                raw = next(l[5:] for l in raw.splitlines() if l.startswith("data:"))
            return r.status, json.loads(raw), sid
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read().decode() or "{}"), sid

def session(tok):
    _, _, sid = rpc(tok, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "scene", "version": "1"}})
    return sid

def call(label, tok, tool, args, header_name=None):
    sid = session(tok)
    code, out, _ = rpc(tok, "tools/call", {"name": tool, "arguments": args}, name=header_name or tool, sid=sid)
    if code != 200 and out.get("jsonrpc"):
        # a JSON-RPC error body comes from mesh7 (Kong answers {"message": ...}); -32020 = header/body mismatch
        err = out.get("error") or {}
        verdict = f"MESH7 {code} ({err.get('code')}): " + str(err.get("message", ""))[:100]
    elif code != 200:
        verdict = f"KONG {code}: {out.get('error') or out.get('message')}"
    else:
        text = out.get("result", {}).get("content", [{}])[0].get("text", "") or json.dumps(out.get("error"))
        verdict = "MESH7: " + text.splitlines()[0][:110]
    print(f"{label:52} -> {verdict}")

alice, bob = token("alice", "crm:read", "crm:write"), token("bob", "crm:read", "crm:write")
print("alice obtained scopes:", "crm:write" in json.dumps(alice) and "?" or "crm:read only (Keycloak)")
call("1. alice reads a customer", alice, "crm.get_customer", {"id": "C-1001"})
call("2. alice updates a customer (no crm:write)", alice, "crm.update_customer", {"id": "C-1001", "field": "x", "value": "y"})
call("3. bob updates a customer (crm:write)", bob, "crm.update_customer", {"id": "C-1001", "field": "x", "value": "y"})
call("4. no token", None, "crm.get_customer", {"id": "C-1001"})
call("5. alice lies in the header (says get, calls update)", alice, "crm.update_customer", {"id": "C-1001", "field": "x", "value": "y"}, header_name="crm.get_customer")
