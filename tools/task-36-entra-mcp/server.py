"""
Entra MCP server (read-only) for a developer/test tenant.

Claude  --HTTPS + API key-->  this server  --app-only token-->  Microsoft Graph

Environment variables (put them in a .env file or set them in the shell):
  TENANT_ID      Directory (tenant) ID of your developer tenant
  CLIENT_ID      Application (client) ID of the app registration
  CERT_PFX_PATH    Path to the certificate .pfx (private key) - preferred credential
  CERT_PASSPHRASE  Passphrase of the .pfx
  CLIENT_SECRET    Client secret value - fallback only if no certificate is set
  MCP_API_KEY    Any long random string; Claude sends it as "Authorization: Bearer <key>"
"""

import hmac
import json
import os

import msal
import requests
import uvicorn
from mcp.server.mcpserver import MCPServer

TENANT_ID = os.environ["TENANT_ID"]
CLIENT_ID = os.environ["CLIENT_ID"]
CERT_PFX_PATH = os.environ.get("CERT_PFX_PATH")
CERT_PASSPHRASE = os.environ.get("CERT_PASSPHRASE")
CLIENT_SECRET = os.environ.get("CLIENT_SECRET")

if CERT_PFX_PATH:  # certificate credential (Microsoft's recommended credential type)
    CREDENTIAL = {"private_key_pfx_path": CERT_PFX_PATH, "passphrase": CERT_PASSPHRASE}
elif CLIENT_SECRET:
    CREDENTIAL = CLIENT_SECRET
else:
    raise SystemExit("Set CERT_PFX_PATH (+ CERT_PASSPHRASE) or CLIENT_SECRET")
MCP_API_KEY = os.environ["MCP_API_KEY"]

GRAPH = "https://graph.microsoft.com"
MAX_CHARS = 60_000  # keep tool output small enough for Claude's context

# --- Graph access (app-only, client credentials) -----------------------------

_msal_app = None  # created on first use, so the server starts even if Entra is unreachable


def _graph_token() -> str:
    global _msal_app
    if _msal_app is None:
        _msal_app = msal.ConfidentialClientApplication(
            client_id=CLIENT_ID,
            client_credential=CREDENTIAL,
            authority=f"https://login.microsoftonline.com/{TENANT_ID}",
        )
    # MSAL caches the token in memory and renews it when it expires.
    result = _msal_app.acquire_token_for_client(scopes=[f"{GRAPH}/.default"])
    if "access_token" not in result:
        raise RuntimeError(f"Token error: {result.get('error')}: {result.get('error_description')}")
    return result["access_token"]


def _get(path: str) -> str:
    # Graph returns paging links (@odata.nextLink) as absolute URLs - accept them, but only for graph.microsoft.com
    if path.startswith(GRAPH + "/"):
        path = path[len(GRAPH):]
    if not (path.startswith("/v1.0/") or path.startswith("/beta/")):
        return "Error: path must start with /v1.0/ or /beta/"
    try:
        resp = requests.get(
            GRAPH + path,
            headers={"Authorization": f"Bearer {_graph_token()}", "ConsistencyLevel": "eventual"},
            timeout=30,
        )
    except Exception as exc:  # network / token problems are returned to Claude, not raised
        return f"Error calling Graph: {exc}"
    text = resp.text if resp.status_code >= 400 else json.dumps(resp.json(), ensure_ascii=False)
    if len(text) > MAX_CHARS:
        text = text[:MAX_CHARS] + "\n...[truncated - use $select, $filter or $top to narrow the query]"
    return f"HTTP {resp.status_code}\n{text}"


# --- MCP tools (GET only = read-only) ------------------------------------------

mcp = MCPServer(
    name="entra-dev-tenant",
    instructions="Read-only access to Microsoft Entra ID in a developer tenant via Microsoft Graph GET requests.",
)


@mcp.tool()
def tenant_info() -> str:
    """Basic information about the tenant: name, verified domains, licences (SKUs)."""
    org = _get("/v1.0/organization?$select=displayName,id,verifiedDomains")
    skus = _get("/v1.0/subscribedSkus?$select=skuPartNumber,consumedUnits,prepaidUnits")
    return f"ORGANIZATION\n{org}\n\nLICENCES\n{skus}"


@mcp.tool()
def graph_get(path: str) -> str:
    """Run a read-only Microsoft Graph GET request.

    path: relative path incl. version and query, e.g.
      /v1.0/users?$select=displayName,userPrincipalName,accountEnabled&$top=50
      /v1.0/groups?$select=displayName,groupTypes,membershipRule
      /v1.0/users/{upn}/memberOf
      /v1.0/auditLogs/signIns?$top=20
      /v1.0/identity/conditionalAccess/policies
    Use $select and $top to keep results small.
    If the result contains @odata.nextLink, pass that full URL as path to get the next page.
    """
    return _get(path)


# --- HTTP app with API-key check -------------------------------------------------


class ApiKeyMiddleware:
    """Rejects every HTTP request without 'Authorization: Bearer <MCP_API_KEY>'."""

    def __init__(self, app):
        self.app = app
        self.expected = f"Bearer {MCP_API_KEY}".encode()

    async def __call__(self, scope, receive, send):
        if scope["type"] == "http":
            supplied = dict(scope["headers"]).get(b"authorization", b"")
            if not hmac.compare_digest(supplied, self.expected):
                await send({"type": "http.response.start", "status": 401,
                            "headers": [(b"content-type", b"text/plain")]})
                await send({"type": "http.response.body", "body": b"Unauthorized"})
                return
        await self.app(scope, receive, send)


# json_response: plain JSON instead of SSE - Cloudflare Quick Tunnels do not support SSE
# stateless_http: no MCP session to lose when the server restarts
app = ApiKeyMiddleware(mcp.streamable_http_app(json_response=True, stateless_http=True))  # MCP endpoint: /mcp

if __name__ == "__main__":
    uvicorn.run(app, host="127.0.0.1", port=8000)
