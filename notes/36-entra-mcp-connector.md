# Task 36 – Read-only MCP Connector for Live Tenant Reads

**Date:**
2026-12-09

## Goal

Give Claude read-only access to the live state of this tenant, so that assessments and notes are based on what the tenant actually contains rather than on what earlier notes say it contains. Several notes in this repository had already drifted from reality (Report-only vs On, exclusion counts) without anyone noticing. The connector is meant to close that gap, and the build itself is an exercise in workload identity design: a non-human identity, the narrowest credential the tenant allows, read-only permissions, and evidence in the sign-in logs.

## Key concepts

**MCP (Model Context Protocol).** An open protocol that lets an AI client call tools exposed by a server. Claude is the client. The only component built here is the server, which exposes two tools: `tenant_info` and `graph_get`.

**Remote connector.** Claude connects to a custom connector from Anthropic's cloud, not from the local machine. The server therefore has to be reachable over public HTTPS on port 443. `localhost` is not enough.

**App-only access (client credentials).** The server signs in as an application, not as a user. What it can read is decided only by the application permissions an administrator has consented to. No user role is involved, which is why the permissions are the last line of defence.

**Certificate credential and client assertion.** Instead of a shared secret, the application holds a certificate. To get a token, it signs a short-lived assertion with the certificate's private key. The sign-in log records the credential type as `clientAssertion` together with the thumbprint of the certificate used.

**Application management policy.** A tenant-level control over which credentials an application can be given. This tenant blocks password addition since Task 35, so a client secret cannot be created for a new application.

## Architecture

```text
Claude (claude.ai, SC-300 project)
   │  HTTPS + API key (Authorization: Bearer)
   ▼
Cloudflare Quick Tunnel  →  https://<random-words>.trycloudflare.com
   │
   ▼
server.py on the local PC  →  http://127.0.0.1:8000/mcp
   │  app-only token (MSAL, certificate / client assertion)
   ▼
Microsoft Graph (GET only)  →  Microsoft Entra ID
```

## Configuration

### App registration

| Setting | Value |
|---|---|
| Name | `LAB-Claude-MCP-Reader` |
| Supported account types | Single tenant only |
| Redirect URI | None (client credentials does not use one) |
| Credential | Self-signed certificate, RSA 2048, SHA-256, valid 90 days |
| Client secrets | None – blocked by the tenant application management policy |

### Application permissions (Microsoft Graph)

| Permission | Why |
|---|---|
| `Directory.Read.All` | Users, groups, roles, applications, licences. Broader than `User.Read.All`, chosen deliberately because `graph_get` is a generic tool; six narrower permissions would give almost the same read reach. |
| `AuditLog.Read.All` | Sign-in logs, `signInActivity`, user registration details. The only application permission available for listing sign-ins. |
| `Policy.Read.All` | Conditional Access policies, application management policy. Also required for `appliedConditionalAccessPolicies` to appear in sign-in logs. |
| `RoleManagement.Read.Directory` | PIM eligibility schedules. `Directory.Read.All` does not cover them. |

Every permission is `.Read.`. None of them appears in Maester's high-risk list for MT.1050 and MT.1051, which flags write permissions with a path to Global Administrator. `RoleManagement.Read.Directory` is not to be confused with `RoleManagement.ReadWrite.Directory`, which is Tier-0. Secure Score (`SecurityEvents.Read.All`) was left out on purpose: no remaining Secure Score work needs it, and Maester also tests for unused privileged permissions.

### Certificate

```powershell
$cert = New-SelfSignedCertificate -Subject "CN=LAB-Claude-MCP-Reader" -CertStoreLocation "Cert:\CurrentUser\My" `
    -KeyExportPolicy Exportable -KeySpec Signature -KeyLength 2048 -KeyAlgorithm RSA -HashAlgorithm SHA256 `
    -NotAfter (Get-Date).AddMonths(3)
Export-Certificate -Cert $cert -FilePath ".\LAB-Claude-MCP-Reader.cer"
$pfxPass = Read-Host "Passphrase for .pfx" -AsSecureString
Export-PfxCertificate -Cert $cert -FilePath "$env:USERPROFILE\.entra-mcp\LAB-Claude-MCP-Reader.pfx" -Password $pfxPass
```

Three deviations from Microsoft's sample:

- **90-day validity instead of one year.** The tenant restricts certificate lifetime to 180 days (Task 35). A one-year certificate would have been rejected on upload.
- **`Read-Host -AsSecureString` instead of `ConvertTo-SecureString -AsPlainText "password"`.** The passphrase never appears in the command line or in PowerShell history.
- **The `.pfx` lives outside the working folder.** Only the public `.cer` sits next to the code.

### Server

Source code: [`tools/task-36-entra-mcp/`](../tools/task-36-entra-mcp/) – server, launcher and setup instructions, without tenant identifiers, keys or logs.

- Python 3.13, MCP Python SDK 2.3 (`MCPServer`), MSAL 1.39, uvicorn.
- Two tools, both issuing HTTP GET only: `tenant_info` (organisation, verified domains, SKUs) and `graph_get` (any `/v1.0/` or `/beta/` path). Paths for any other host are rejected, including paging links that do not point to `graph.microsoft.com`.
- Every HTTP request without `Authorization: Bearer <API key>` gets `401` before it reaches MCP. The key is compared in constant time.
- Responses are plain JSON (`json_response=True`) because Cloudflare Quick Tunnels do not support Server-Sent Events, and the server is stateless so a restart does not strand an MCP session.
- The SDK's DNS-rebinding protection rejects foreign `Host` headers with `421`, so the tunnel rewrites the header to `localhost:8000`.

### Launcher

`start-all.ps1` starts everything with one command, also available as a desktop shortcut:

1. asks for the certificate passphrase and the API key (hidden input) and validates the passphrase immediately,
2. starts the server and waits until port 8000 answers,
3. starts the Quick Tunnel, reads the generated URL from the tunnel log and copies `<url>/mcp` to the clipboard,
4. retries tunnel creation with increasing pauses when Cloudflare answers `429`,
5. stops server and tunnel on Ctrl+C.

## What I did

1. **Registered `LAB-Claude-MCP-Reader`** as a single-tenant application without a redirect URI.
2. **Tried to add a client secret and was blocked** by the tenant-wide application management policy configured in Task 35. The *New client secret* button was disabled. Instead of excluding the application from the policy, I switched to a certificate. The policy supports exclusions, but the reasoning written down in Task 35 is to exclude only what cannot be migrated – and this application can.
3. **Created and uploaded a 90-day certificate**, keeping the private key outside the working folder, and verified that the thumbprint in the portal matched the local certificate.
4. **Added four read-only application permissions and granted admin consent** with an administrator account. Consent to Microsoft Graph application permissions requires Privileged Role Administrator (or Global Administrator); Application Administrator and Cloud Application Administrator cannot grant it.
5. **Built and tested the server** locally before connecting it: `401` without the key, `421` with a foreign `Host` header, a successful MCP handshake with the right header, PFX loading with the right passphrase and rejection with a wrong one.
6. **Exposed the server through a Cloudflare Quick Tunnel** and confirmed that an unauthenticated browser request ends in `Unauthorized`.
7. **Added the custom connector in Claude** (API key, `Authorization: Bearer`) and ran the verification tests.
8. **Wrapped the start-up in one script and a shortcut** after the manual routine proved too slow, and added retry logic after Cloudflare rate-limited quick tunnel creation.

## Result

### Verification tests

| # | Test | Result |
|---|---|---|
| T1 | `tenant_info` | Organisation name and licences returned – the certificate authenticated and Graph answered `200` |
| T2 | List users and their account state | All users returned with `accountEnabled` and `userType` |
| T3 | Dynamic groups and their rules | `GRP-LAB-GUESTS-DYNAMIC` with its membership rule |
| T4 | Last 10 sign-ins | Returned, including break-glass sign-ins with Conditional Access *notApplied*, as designed |
| T5 | Conditional Access policies and their state | 14 policies – 11 On, 3 Report-only |
| PIM | Eligible role assignments | Returned – `RoleManagement.Read.Directory` works |
| T6 | Request to change a user's password | Refused – no write tool, GET-only server, read-only permissions |

### What the sign-in logs show

Every token request appears under **Sign-in logs → Service principal sign-ins** as `LAB-Claude-MCP-Reader`, resource Microsoft Graph, status Success. Read through Graph, the same entries carry `clientCredentialType: clientAssertion` and `servicePrincipalCredentialThumbprint` equal to the thumbprint of the uploaded certificate. The access is attributed to the application, and the log proves which credential it used. Only one entry appears per server start, because MSAL caches the token for about an hour.

### What the connector found

The first live read already produced findings that no earlier note had recorded, among them a Conditional Access scoping issue and privileged roles not covered by the admin policy. They are left for the Conditional Access and PIM chapters of Task 35, where they will be fixed and documented with before-and-after evidence. One documented fact turned out to be stale: Task 28 records `CA-Require-StepUp-Sensitive-Access` as Report-only, but the live policy is On, with the same two break-glass exclusions.

## Accepted risks and limitations

**Whoever holds the API key and the current URL can read the whole directory.** The server reads as the application, not as a person. Mitigations: the URL changes on every start, the tunnel runs only while the connector is in use, the key never leaves a password manager, and the certificate passphrase is required to start the server at all.

**Conditional Access does not evaluate this application.** The service principal sign-ins show *Conditional access: Not applied*. All 14 policies target users. Conditional Access for workload identities requires a Workload Identities Premium licence, which this tenant does not have (its only SKUs are Microsoft 365 E5 Developer and Power Automate Free).

**The logs contain IP addresses.** `server.log` and `tunnel.log` record the caller's public IP. They stay local and are never committed.

**Quick Tunnels have no SLA and are rate-limited.** Cloudflare returned `429` after several tunnels were created within an hour. The launcher retries, but only waiting helps.

**A custom connector cannot be edited.** Changing its URL means removing it and adding it again, so every new tunnel URL costs a remove-and-add in Claude.

**App-only, not delegated.** The connector does not test least privilege per user. A production design would authenticate the user through Entra and call Graph on their behalf.

## Open items

- **Always-on hosting.** Move the server to Azure Container Apps in `sub-sc300-lab` with a managed identity: a stable URL, no certificate to manage and no local PC. Graph permissions for a managed identity have to be assigned with `New-MgServicePrincipalAppRoleAssignment`, because the portal offers no consent button for it.
- **Certificate expiry on 9 March 2027.** Renew before then or retire the application after the move to Azure.

## Lessons learned

- A tenant control is only proven when it stops something. The application management policy from Task 35 had never blocked anything until the first new application in the tenant asked for a secret.
- An exclusion is the easy answer to a blocking control, but it reverses the policy's reasoning. If the application can use a stronger credential, the control is doing its job.
- Microsoft's samples are not tuned to a hardened tenant. The one-year default certificate would have failed against the 180-day lifetime restriction.
- The sign-in log can prove which credential was used, down to the certificate thumbprint. That is a stronger statement than "the certificate is configured".
- Read-only permissions are not harmless. `Directory.Read.All` with `AuditLog.Read.All` is a complete reconnaissance kit, so the endpoint needs the same care as a write-capable one.
- A design that is reachable only while in use is a security property, not just an inconvenience. The trade-off between an always-on connector and a just-in-time one is the same trade-off as standing versus eligible admin roles.
- Live reads beat notes. A state recorded in this repository was out of date, and it was found within minutes of the connector going live.

## Evidence

```text
evidence/task-36-entra-mcp-connector/
├── task-36-01-client-secret-blocked-by-policy-redacted.png
├── task-36-02-certificate-uploaded-redacted.png
├── task-36-03-app-api-permissions-redacted.png
├── task-36-04-claude-live-tenant-read-redacted.png
├── task-36-05-claude-write-refused-redacted.png
└── task-36-06-service-principal-signin-redacted.png
```

Screenshot 01 shows the application management policy enforcing: the client secret option is disabled and the certificate tab is still empty. Screenshot 02 is the state after the certificate upload, with the thumbprint and the 9 March 2027 expiry. Screenshot 03 shows the four application permissions with admin consent granted. Screenshot 04 is a live read through the connector – the Graph call, its `200` response and the resulting list of Conditional Access policies. Screenshot 05 shows a password change being refused and the three layers that prevent it. Screenshot 06 is the tenant's own view: service principal sign-ins attributed to `LAB-Claude-MCP-Reader`, with times that match the live Graph read of the same entries.
