# Read-only Entra MCP server (Task 36)

A small [MCP](https://modelcontextprotocol.io) server that lets Claude read a Microsoft Entra ID tenant through Microsoft Graph – **GET requests only**. It runs locally and is exposed to Claude through a Cloudflare Quick Tunnel. Design decisions, permissions and test results are documented in [Task 36](../../notes/36-entra-mcp-connector.md).

```text
Claude ──HTTPS + API key──► Cloudflare Quick Tunnel ──► server.py (127.0.0.1:8000/mcp)
                                                           │ app-only token (certificate)
                                                           ▼
                                                     Microsoft Graph (GET)
```

## Tools

| Tool | What it does |
|---|---|
| `tenant_info` | Organisation name, verified domains, licences (SKUs) |
| `graph_get` | Any Graph GET under `/v1.0/` or `/beta/`; paging links accepted only for `graph.microsoft.com` |

## Security model

- **Read-only by design, three layers:** no write tool exists, the code sends GET only, and the app registration holds only `*.Read.*` application permissions.
- **Certificate, not a secret.** The app authenticates with a certificate (client assertion). The `.pfx` stays outside this folder and its passphrase is typed at start-up, never stored.
- **API key on every request.** Requests without `Authorization: Bearer <key>` get `401`; the key is compared in constant time and typed at start-up.
- **Just-in-time exposure.** The tunnel exists only while `start-all.ps1` runs; the URL changes on every start.

## Prerequisites

1. App registration (single tenant) with a certificate credential and these **application** permissions, admin consent granted:
   `Directory.Read.All`, `AuditLog.Read.All`, `Policy.Read.All`, `RoleManagement.Read.Directory`
2. Python 3.10+ and [`cloudflared`](https://github.com/cloudflare/cloudflared/releases)
3. A custom connector in Claude (sign-in method **API key**, sent as `Authorization: Bearer`)

## Setup

```powershell
py -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
```

In `start-all.ps1`, replace the two placeholders with your **Directory (tenant) ID** and **Application (client) ID**, and point `CERT_PFX_PATH` to your `.pfx`. Do not commit the edited file.

## Run

```powershell
powershell -ExecutionPolicy Bypass -File .\start-all.ps1
```

The script asks for the certificate passphrase and the API key (hidden input), starts the server and the tunnel, retries when Cloudflare rate-limits tunnel creation (`429`), and copies the connector URL to the clipboard. **Ctrl+C** stops both.

A custom connector in Claude cannot be edited, so after each start remove the old connector and add a new one with the copied URL.

## Not in this folder – on purpose

`venv/`, logs (`server.log`, `tunnel.log` contain caller IP addresses), certificates and keys (`*.pfx`, `*.cer`) and any file with real tenant or client IDs. See `.gitignore`.
