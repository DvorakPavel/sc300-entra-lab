# Task 36 – Read-only MCP Connector for Live Tenant Reads

**Date:**
2026-12-09 (Phase 1) / 2026-12-11 (Phase 2)

## Goal

Give Claude read-only access to the live state of this tenant, so that assessments and notes are based on what the tenant actually contains rather than on what earlier notes say it contains. Several notes in this repository had already drifted from reality (Report-only vs On, exclusion counts) without anyone noticing. The connector is meant to close that gap.

Phase 1 builds the connector as a workload identity: an own MCP server, a non-human identity, the narrowest credential the tenant allows, read-only application permissions and evidence in the sign-in logs. Phase 2 replaces it with Microsoft's hosted MCP server and delegated access through a dedicated read-only account. The same reads then pass through a person's sign-in, Conditional Access and PIM, and are limited by what that person's role allows.

## Key concepts

**MCP (Model Context Protocol).** An open protocol that lets an AI client call tools exposed by a server. Claude is the client. In Phase 1 the server is built here. In Phase 2 Microsoft runs it.

**Remote connector.** Claude connects to a custom connector from Anthropic's cloud, not from the local machine. The server therefore has to be reachable over public HTTPS on port 443. `localhost` is not enough.

**App-only access (client credentials).** The client signs in as an application, not as a user. What it can read is decided only by the application permissions an administrator has consented to. No user role is involved, which is why the permissions are the last line of defence.

**Certificate credential and client assertion.** Instead of a shared secret, the application holds a certificate. To get a token, it signs a short-lived assertion with the certificate's private key. The sign-in log records the credential type as `clientAssertion` together with the thumbprint of the certificate used.

**Application management policy.** A tenant-level control over which credentials an application can be given. This tenant blocks password addition since Task 35, so a client secret cannot be created for a new application.

**Delegated access and effective permissions.** A delegated token is issued to an application acting for a signed-in user. Graph allows a call only when the consented delegated scope permits it *and* the user's own role permits it. Effective access is the intersection of the two: a scope such as `Policy.Read.All` is useless to a user without a role that may read policies.

**Public client.** An application that cannot keep a secret, such as a desktop or mobile client. It is registered under *Mobile and desktop applications*, holds no credential, and Entra does not ask it for one at sign-in.

**MCP elicitation.** A way for a server to ask the user for confirmation through the client before it acts. Microsoft's MCP server requires it for write operations. Claude does not support it yet, so the server denies every write coming from Claude and only read tools work.

## Phase 1 – Own MCP server, app-only access (9 December 2026)

### Architecture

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

### Configuration

#### App registration

| Setting | Value |
|---|---|
| Name | `LAB-Claude-MCP-Reader-app` – renamed from `LAB-Claude-MCP-Reader` on 11 December 2026, so that it cannot be confused with the Phase 2 account `lab-claude-reader`. Screenshots 01–06 show the original name. |
| Supported account types | Single tenant only |
| Redirect URI | None (client credentials does not use one) |
| Credential | Self-signed certificate, RSA 2048, SHA-256, valid 90 days |
| Client secrets | None – blocked by the tenant application management policy |

#### Application permissions (Microsoft Graph)

| Permission | Why |
|---|---|
| `Directory.Read.All` | Users, groups, roles, applications, licences. Broader than `User.Read.All`, chosen deliberately because `graph_get` is a generic tool; six narrower permissions would give almost the same read reach. |
| `AuditLog.Read.All` | Sign-in logs, `signInActivity`, user registration details. The only application permission available for listing sign-ins. |
| `Policy.Read.All` | Conditional Access policies, application management policy. Also required for `appliedConditionalAccessPolicies` to appear in sign-in logs. |
| `RoleManagement.Read.Directory` | PIM eligibility schedules. `Directory.Read.All` does not cover them. |

Every permission is `.Read.`. None of them appears in Maester's high-risk list for MT.1050 and MT.1051, which flags write permissions with a path to Global Administrator. `RoleManagement.Read.Directory` is not to be confused with `RoleManagement.ReadWrite.Directory`, which is Tier-0. Secure Score (`SecurityEvents.Read.All`) was left out on purpose: no remaining Secure Score work needs it, and Maester also tests for unused privileged permissions.

#### Certificate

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

#### Server

Source code: [`tools/task-36-entra-mcp/`](../tools/task-36-entra-mcp/) – server, launcher and setup instructions, without tenant identifiers, keys or logs.

- Python 3.13, MCP Python SDK 2.3 (`MCPServer`), MSAL 1.39, uvicorn.
- Two tools, both issuing HTTP GET only: `tenant_info` (organisation, verified domains, SKUs) and `graph_get` (any `/v1.0/` or `/beta/` path). Paths for any other host are rejected, including paging links that do not point to `graph.microsoft.com`.
- Every HTTP request without `Authorization: Bearer <API key>` gets `401` before it reaches MCP. The key is compared in constant time.
- Responses are plain JSON (`json_response=True`) because Cloudflare Quick Tunnels do not support Server-Sent Events, and the server is stateless so a restart does not strand an MCP session.
- The SDK's DNS-rebinding protection rejects foreign `Host` headers with `421`, so the tunnel rewrites the header to `localhost:8000`.

#### Launcher

`start-all.ps1` starts everything with one command, also available as a desktop shortcut:

1. asks for the certificate passphrase and the API key (hidden input) and validates the passphrase immediately,
2. starts the server and waits until port 8000 answers,
3. starts the Quick Tunnel, reads the generated URL from the tunnel log and copies `<url>/mcp` to the clipboard,
4. retries tunnel creation with increasing pauses when Cloudflare answers `429`,
5. stops server and tunnel on Ctrl+C.

### What I did

1. **Registered `LAB-Claude-MCP-Reader-app`** as a single-tenant application without a redirect URI.
2. **Tried to add a client secret and was blocked** by the tenant-wide application management policy configured in Task 35. The *New client secret* button was disabled. Instead of excluding the application from the policy, I switched to a certificate. The policy supports exclusions, but the reasoning written down in Task 35 is to exclude only what cannot be migrated – and this application can.
3. **Created and uploaded a 90-day certificate**, keeping the private key outside the working folder, and verified that the thumbprint in the portal matched the local certificate.
4. **Added four read-only application permissions and granted admin consent** with an administrator account. Consent to Microsoft Graph application permissions requires Privileged Role Administrator (or Global Administrator); Application Administrator and Cloud Application Administrator cannot grant it.
5. **Built and tested the server** locally before connecting it: `401` without the key, `421` with a foreign `Host` header, a successful MCP handshake with the right header, PFX loading with the right passphrase and rejection with a wrong one.
6. **Exposed the server through a Cloudflare Quick Tunnel** and confirmed that an unauthenticated browser request ends in `Unauthorized`.
7. **Added the custom connector in Claude** (API key, `Authorization: Bearer`) and ran the verification tests.
8. **Wrapped the start-up in one script and a shortcut** after the manual routine proved too slow, and added retry logic after Cloudflare rate-limited quick tunnel creation.

### Result

#### Verification tests

| # | Test | Result |
|---|---|---|
| T1 | `tenant_info` | Organisation name and licences returned – the certificate authenticated and Graph answered `200` |
| T2 | List users and their account state | All users returned with `accountEnabled` and `userType` |
| T3 | Dynamic groups and their rules | `GRP-LAB-GUESTS-DYNAMIC` with its membership rule |
| T4 | Last 10 sign-ins | Returned, including break-glass sign-ins with Conditional Access *notApplied*, as designed |
| T5 | Conditional Access policies and their state | 14 policies – 11 On, 3 Report-only |
| PIM | Eligible role assignments | Returned – `RoleManagement.Read.Directory` works |
| T6 | Request to change a user's password | Refused – no write tool, GET-only server, read-only permissions |

#### What the sign-in logs show

Every token request appears under **Sign-in logs → Service principal sign-ins** as `LAB-Claude-MCP-Reader-app`, resource Microsoft Graph, status Success. Read through Graph, the same entries carry `clientCredentialType: clientAssertion` and `servicePrincipalCredentialThumbprint` equal to the thumbprint of the uploaded certificate. The access is attributed to the application, and the log proves which credential it used. Only one entry appears per server start, because MSAL caches the token for about an hour.

#### What the connector found

The first live read already produced findings that no earlier note had recorded, among them a Conditional Access scoping issue and privileged roles not covered by the admin policy. They are left for the Conditional Access and PIM chapters of Task 35, where they will be fixed and documented with before-and-after evidence. One documented fact turned out to be stale: Task 28 records `CA-Require-StepUp-Sensitive-Access` as Report-only, but the live policy is On, with the same two break-glass exclusions.

### Accepted risks and limitations

**Whoever holds the API key and the current URL can read the whole directory.** The server reads as the application, not as a person. Mitigations: the URL changes on every start, the tunnel runs only while the connector is in use, the key never leaves a password manager, and the certificate passphrase is required to start the server at all.

**Conditional Access does not evaluate this application.** The service principal sign-ins show *Conditional access: Not applied*. All 14 policies target users. Conditional Access for workload identities requires a Workload Identities Premium licence, which this tenant does not have (its only SKUs are Microsoft 365 E5 Developer and Power Automate Free).

**The logs contain IP addresses.** `server.log` and `tunnel.log` record the caller's public IP. They stay local and are never committed.

**Quick Tunnels have no SLA and are rate-limited.** Cloudflare returned `429` after several tunnels were created within an hour. The launcher retries, but only waiting helps.

**A custom connector cannot be edited.** Changing its URL means removing it and adding it again, so every new tunnel URL costs a remove-and-add in Claude.

**App-only, not delegated.** The connector does not test least privilege per user. A production design would authenticate the user through Entra and call Graph on their behalf. That is Phase 2.

## Phase 2 – Microsoft MCP Server for Enterprise, delegated access (11 December 2026)

### Why a second phase

Phase 1 works, but it reads as an application. No person signs in, Conditional Access does not evaluate it, and while it runs it can read the whole directory. It also runs only on demand: the local PC has to be on, the launcher has to be started, and every new tunnel URL means removing and re-adding the connector in Claude.

Always-on hosting in Azure Container Apps was considered and rejected. The lab subscription is Pay-As-You-Go, which has no spending cap: a budget only sends an alert, and the lab must never cost anything.

Microsoft now hosts an MCP server for Entra and Microsoft Graph, the **Microsoft MCP Server for Enterprise**. Microsoft runs the server, Claude signs in as a user, and access is bounded by that user's roles, Conditional Access and PIM. The design question therefore moves from "how narrow can the application's permissions be" to "which person may read what, and when".

### Architecture

```text
Claude (claude.ai, SC-300 project)
   │  OAuth sign-in through the public client LAB-Claude-MCP-Client
   │  user: lab-claude-reader – passkey enforced by Conditional Access
   │  tokens redeemed and refreshed by Anthropic's connector service
   ▼
Microsoft MCP Server for Enterprise  →  https://mcp.svc.cloud.microsoft/admin
   │  delegated token: 6 consented scopes ∩ the user's directory roles
   ▼
Microsoft Graph  →  Microsoft Entra ID
```

The older `/enterprise` endpoint is deprecated in favour of `/admin`.

### Configuration

#### Technical account

| Setting | Value |
|---|---|
| Display name | `LAB Claude Reader` |
| Username | `lab-claude-reader` |
| Type | Cloud-only member account, used only by me |
| Licence | Microsoft 365 E5 Developer – the only SKU in the tenant |
| Sign-in | Device-bound passkey in Microsoft Authenticator |
| Group | `GRP-LAB-ADMINS` (role-assignable, holds no roles) |
| Directory role | Global Reader – PIM eligible, direct assignment |

**Why a group and not the role.** `CA-Admin-Require-Phishing-Resistant-MFA` targets four directory roles plus `GRP-LAB-ADMINS`. A policy that targets a directory role does not cover a user who holds that role only as PIM eligible, until the role is activated. That is a known gap. The eligible user can sign in under weaker controls and then activate the role. Membership in `GRP-LAB-ADMINS` puts the account in scope from its first sign-in.

**Condition attached to that choice.** `GRP-LAB-ADMINS` is role-assignable and holds no roles today. If a role is ever assigned to that group, this account would inherit it silently. The account has to leave the group first.

#### Global Reader – PIM role settings

The default settings for Global Reader required only a justification on activation. They were tightened to match the other admin roles:

| Setting | Value |
|---|---|
| Activation maximum duration | 4 hours |
| On activation, require | Azure MFA |
| Require justification on activation | Yes |
| Require approval to activate | No |
| Allow permanent eligible assignment | No – eligible assignments expire after 3 months |
| Allow permanent active assignment | No – active assignments expire after 6 months |
| Require Azure MFA and justification on active assignment | Yes |
| Notifications | Role assignment and activation alerts also sent to the admin account |

The eligible assignment runs from 11 December 2026 to 11 March 2027.

#### Client app registration

| Setting | Value |
|---|---|
| Name | `LAB-Claude-MCP-Client` |
| Supported account types | Single tenant only |
| Platform | Public client/native (mobile & desktop) |
| Redirect URI | `https://claude.ai/api/mcp/auth_callback` |
| Credentials | None – a public client holds no secret or certificate |
| Assignment required (enterprise application) | Yes – only `LAB Claude Reader` is assigned |

Delegated permissions (Microsoft Graph), admin consent granted on the API permissions page:

| Permission | Why |
|---|---|
| `MCP.Server.Access` | Required to call the Microsoft MCP Server at all |
| `User.Read` | Sign-in and the user's own profile |
| `Directory.Read.All` | Users, groups, roles, applications |
| `AuditLog.Read.All` | Sign-in logs |
| `Policy.Read.All` | Conditional Access and other policies |
| `RoleManagement.Read.Directory` | Role assignments and PIM schedules |

Admin consent was granted in the portal and not at the first sign-in. The client asks only for the minimum scopes when a user signs in, so consent given there would not cover the read scopes.

#### Connector in Claude

| Setting | Value |
|---|---|
| Name | `Entra-lab-MS` |
| URL | `https://mcp.svc.cloud.microsoft/admin` |
| OAuth Client ID (Advanced settings) | Application ID of `LAB-Claude-MCP-Client` |
| OAuth Client Secret | Empty |
| Read-only tools (`microsoft_graph_get`, `…_list_properties`, `…_suggest_queries`) | Needs approval |
| Write/delete tools (`microsoft_graph_post`, `…_patch`, `…_put`, `…_delete`, `request_access`) | Blocked |

### What I did

1. **Created `lab-claude-reader`**, registered a device-bound passkey in Microsoft Authenticator and added the account to `GRP-LAB-ADMINS`. The first sign-in after the membership change used the passkey, with `CA-Admin-Require-Phishing-Resistant-MFA` applied through the group.
2. **Tightened the Global Reader role settings in PIM.** The first save still lacked a justification on activation and MFA on active assignment. A live read of the role policy caught it, and it was corrected.
3. **Assigned Global Reader as eligible**, directly to the user, for 90 days.
4. **Registered `LAB-Claude-MCP-Client`** as a single-tenant public client with the Claude redirect URI, added the six delegated permissions and granted admin consent.
5. **Restricted the enterprise application.** A live read after the portal steps showed *Assignment required* still off, and my own admin account was assigned instead of the technical account. I removed that assignment, assigned `LAB Claude Reader` and switched *Assignment required* on.
6. **Added the connector in Claude** with the client ID and an empty secret, and signed in as `lab-claude-reader` with the passkey.
7. **Blocked all write and delete tools** in the connector's permissions in Claude. After that they were no longer offered to the session at all.
8. **Ran the tests** with Global Reader inactive, activated the role through PIM (MFA and justification), and repeated them.
9. **Removed the Phase 1 connector from Claude and stopped the local server.** The Phase 1 application stays in the tenant for now (see Open items).

### Result

#### Verification tests

All tests ran through `Entra-lab-MS`, signed in as `LAB Claude Reader`.

| # | Test | Global Reader inactive | Global Reader active |
|---|---|---|---|
| D1 | `/me` | `200` – LAB Claude Reader | – |
| D2 | Count users | `200` – 29 users | – |
| D3 | Conditional Access policies | `403` *AccessDenied*, Global Reader listed among the required roles | `200` after a new token – 14 policies, 11 On, 3 Report-only |
| D4 | Sign-in logs | `403` *User is not in the allowed roles* | `200` immediately |
| D5 | Any write | Write tools blocked in Claude and not available to the session | – |

The `403` responses list the token scopes, and `Policy.Read.All` and `AuditLog.Read.All` are in them. The scope was there and the role was missing. With the same consented permissions, only the PIM activation turned `403` into `200`. The Conditional Access query needed a new token (disconnect and connect in Claude), because the token issued before the activation did not yet carry Global Reader.

#### What the sign-in logs show

The connector sign-in appears under `LAB-Claude-MCP-Client` with a device-bound passkey and `CA-Admin-Require-Phishing-Resistant-MFA` applied through `GRP-LAB-ADMINS`. A later reconnect did not ask for the passkey again. Nothing was configured for that: the browser still held the Entra session opened with the passkey a few minutes earlier, and that session satisfied the authentication strength. Conditional Access still evaluated and applied the policy, so it is session reuse, not a bypass.

### Accepted risks and limitations

- **Global Reader is privileged.** It reads everything a Global Administrator can see. Hence eligible only, activation with MFA and justification for at most 4 hours, and eligibility expiring after 90 days.
- **A user account for an AI client.** Microsoft prefers a managed identity or a service principal for unattended access – that was Phase 1. Here a person signs in interactively, so a dedicated, cloud-only, read-only admin account used only by me is acceptable (CIS 1.1.1).
- **Anthropic's connector service holds the refresh token** and requests tokens from the United States. The emergency stop is *Revoke sessions* on `LAB Claude Reader`. Location-based Conditional Access for admins would break the connector.
- **No sign-in frequency for admins yet,** so the passkey is required at the start of a session, not on every reconnect. Planned for the Conditional Access chapter of Task 35.
- **Licence.** The E5 Developer licence fails CIS 1.1.4 (identity-only licence for admins). The developer tenant has no other SKU.

### Phase 1 and Phase 2 compared

| | Phase 1 – own server | Phase 2 – Microsoft MCP Server |
|---|---|---|
| Identity | Application (`LAB-Claude-MCP-Reader-app`) | User (`lab-claude-reader`) through `LAB-Claude-MCP-Client` |
| Credential | Certificate, 90 days | Passkey, no credential in the client |
| Permissions | 4 application permissions, always effective | 6 delegated scopes, limited by the user's role |
| Privileged reads | Always, while the server runs | Only while Global Reader is active (PIM) |
| Conditional Access | Not applied (no Workload Identities Premium) | Applied – passkey required |
| Availability | Only while the PC, server and tunnel run | Always, hosted by Microsoft |
| Writes | No write tool exists | Write tools exist, blocked in Claude and denied by the server |
| Cost | None | None |

## Open items

- **Phase 1 application.** The Phase 1 connector is removed and the server is stopped, but `LAB-Claude-MCP-Reader-app` still holds its certificate and four application permissions until 9 March 2027. Unused application permissions without Conditional Access are now the riskier of the two paths. Either remove the certificate or disable the service principal, and keep the application only as documentation.
- **Renew the Global Reader eligibility** before 11 March 2027.
- **Conditional Access chapter of Task 35:** a sign-in frequency for admin accounts and the eligible-role gap in `CA-Admin-Require-Phishing-Resistant-MFA`, followed by a Maester re-run.

## Lessons learned

### Phase 1

- A tenant control is only proven when it stops something. The application management policy from Task 35 had never blocked anything until the first new application in the tenant asked for a secret.
- An exclusion is the easy answer to a blocking control, but it reverses the policy's reasoning. If the application can use a stronger credential, the control is doing its job.
- Microsoft's samples are not tuned to a hardened tenant. The one-year default certificate would have failed against the 180-day lifetime restriction.
- The sign-in log can prove which credential was used, down to the certificate thumbprint. That is a stronger statement than "the certificate is configured".
- Read-only permissions are not harmless. `Directory.Read.All` with `AuditLog.Read.All` is a complete reconnaissance kit, so the endpoint needs the same care as a write-capable one.
- A design that is reachable only while in use is a security property, not just an inconvenience. The trade-off between an always-on connector and a just-in-time one is the same trade-off as standing versus eligible admin roles.
- Live reads beat notes. A state recorded in this repository was out of date, and it was found within minutes of the connector going live.

### Phase 2

- Delegated access is an intersection, and it can be shown, not just stated. The same consented scopes returned `403` and then `200`; the only change in between was a PIM activation.
- Targeting Conditional Access by directory role misses PIM-eligible users. A user or group target closes the gap.
- A hosted service removed the need for my own server, tunnel and certificate, and moved the access control to where it belongs: the person signing in.
- The portal flow is not the final state. The enterprise application ended up with the wrong account assigned and *Assignment required* still off, and only a live read showed it.

## Evidence

```text
evidence/task-36-entra-mcp-connector/
├── task-36-01-client-secret-blocked-by-policy-redacted.png
├── task-36-02-certificate-uploaded-redacted.png
├── task-36-03-app-api-permissions-redacted.png
├── task-36-04-claude-live-tenant-read-redacted.png
├── task-36-05-claude-write-refused-redacted.png
├── task-36-06-service-principal-signin-redacted.png
├── task-36-07-global-reader-role-settings-redacted.png
├── task-36-08-tech-account-global-reader-eligible-redacted.png
├── task-36-09-client-app-delegated-permissions-redacted.png
├── task-36-10-client-app-assignment-required-redacted.png
├── task-36-11-connector-added-redacted.png
├── task-36-12-delegated-403-before-activation-redacted.png
├── task-36-13-write-tools-blocked-redacted.png
├── task-36-14-delegated-read-after-activation-redacted.png
└── task-36-15-connector-signin-ca-applied-redacted.png
```

**Phase 1.** Screenshot 01 shows the application management policy enforcing: the client secret option is disabled and the certificate tab is still empty. Screenshot 02 is the state after the certificate upload, with the thumbprint and the 9 March 2027 expiry. Screenshot 03 shows the four application permissions with admin consent granted. Screenshot 04 is a live read through the connector – the Graph call, its `200` response and the resulting list of Conditional Access policies. Screenshot 05 shows a password change being refused and the three layers that prevent it. Screenshot 06 is the tenant's own view: service principal sign-ins attributed to the application under its original name `LAB-Claude-MCP-Reader`, with times that match the live Graph read of the same entries.

**Phase 2.** Screenshot 07 shows the tightened PIM role settings for Global Reader. Screenshot 08 is the eligible assignment of `LAB Claude Reader`, direct, ending on 11 March 2027. Screenshot 09 shows the six delegated permissions on `LAB-Claude-MCP-Client`, all granted for the tenant. Screenshot 10 shows the enterprise application with `LAB Claude Reader` as its only assignment. Screenshot 11 is the connector in Claude, connected to the `/admin` endpoint. Screenshot 12 is the raw `403` from Graph with Global Reader inactive, including the token scopes that prove the scope was present. Screenshot 13 shows every write and delete tool blocked in Claude. Screenshot 14 is the same Conditional Access query after the PIM activation, now `200` with all 14 policies. Screenshot 15 is the tenant's view of the connector sign-in: `LAB-Claude-MCP-Client`, a device-bound passkey, and the requirement `AS-Passkey-Authenticator-Only` coming from Conditional Access.
