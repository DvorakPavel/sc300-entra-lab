# SC-300 Entra ID Lab - Hands-on Identity & Access Management

36 hands-on tasks. Real M365 tenant. Real problems. Real fixes.

A Microsoft Entra ID environment built from scratch and hardened against benchmarks: every configuration, every mistake and every fix documented with evidence from a live tenant. Each task maps to an [SC-300 exam objective](https://learn.microsoft.com/en-us/credentials/certifications/resources/study-guides/sc-300).

## Highlights

- **A break-glass account one SMS retirement away from failing.** No tool flagged it: Secure Score had it dismissed, Maester skipped it. Found by hand in [Task 34](notes/34-tenant-security-assessment-and-hardening.md).
- **Benchmark-driven hardening with zero regressions.** Maester 159 → 177 passed across Entra ID and Microsoft 365, including an MFA policy that turned out to apply to nobody. [Task 35](notes/35-entra-id-remediation.md)
- **Claude reading the live tenant, read-only.** A PIM-gated MCP connector that cannot write, later held by Conditional Access to Czechia and the vendor's published IP ranges. [Task 36](notes/36-entra-mcp-connector.md)

## Environment

| Component | Detail |
|---|---|
| Tenant | Microsoft 365 E5 Developer, Entra ID P2 |
| Azure | Pay-As-You-Go subscription for workload identity and resource access tasks |
| Identities | 6 lab users, 2 break-glass accounts, 1 admin, 1 read-only technical account, sample users |
| Tools | Entra admin center, Microsoft Graph PowerShell, Graph Explorer, Maester |

## Lab Tasks & SC-300 Exam Mapping

### Domain 1 — Implement and Manage User Identities (20–25%)

| Task | Title | Skills covered |
|---|---|---|
| 01 | [Tenant Foundation](notes/01-tenant-foundation.md) | Tenant configuration, branding, user/group settings |
| 02 | [Lab Identities and Groups](notes/02-lab-identities-and-groups.md) | Create and manage users and groups |
| 03 | [Admin Role Model](notes/03-admin-role-model.md) | Built-in Entra roles, least privilege, break-glass accounts |
| 04 | [Authentication Foundation & SSPR](notes/04-authentication-foundation-and-sspr-pilot.md) | Self-service password reset, authentication methods |
| 05 | [End User Registration](notes/05-end-user-registration-and-first-auth-test.md) | User registration experience, MFA enrollment |
| 19 | [External Identities — B2B Guest Access](notes/19-external-identities-b2b-guest-access.md) | External collaboration, guest user lifecycle |
| 24 | [Administrative Units](notes/24-administrative-units.md) | Scoped administration, restricted management |
| 30 | [Custom Security Attributes](notes/30-custom-security-attributes.md) | Attribute sets, definitions, assignments |
| 31 | [Cross-tenant Access Settings](notes/31-cross-tenant-access-settings.md) | Inbound/outbound trust, MFA trust, device compliance |
| 32 | [Bulk Operations — PowerShell & Graph](notes/32-bulk-operations-powershell-graph.md) | Graph SDK, bulk user updates, role assignment reports, OData queries |

### Domain 2 — Implement Authentication and Access Management (25–30%)

| Task | Title | Skills covered |
|---|---|---|
| 06 | [First Conditional Access Baseline](notes/06-first-conditional-access-baseline.md) | CA policy design, pilot deployment |
| 07 | [Block Legacy Authentication](notes/07-block-legacy-authentication.md) | Legacy protocol blocking |
| 08 | [Broad MFA — Report-only](notes/08-broad-mfa-report-only.md) | Tenant-wide MFA, report-only monitoring |
| 09 | [Risk-based Conditional Access](notes/09-risk-based-ca.md) | Sign-in risk, user risk policies |
| 10 | [Authentication Strengths](notes/10-authentication-strengths.md) | Authentication strength policies, phishing-resistant MFA |
| 20 | [Identity Protection](notes/20-identity-protection.md) | Risk detection, remediation, risk-based policies |
| 21 | [Terms of Use](notes/21-terms-of-use.md) | ToU creation, CA integration |
| 22 | [Named Locations](notes/22-named-locations.md) | Trusted/untrusted locations, country-based blocking |
| 27 | [Password Protection](notes/27-password-protection.md) | Banned password lists, password policies |
| 28 | [Authentication Context](notes/28-authentication-context.md) | Authentication contexts, step-up authentication |
| 29 | [CA Session Management](notes/29-ca-session-management.md) | Sign-in frequency, persistent sessions, CAE |
| 33 | [Tenant Hardening & Final Review](notes/33-tenant-hardening-final-review.md) | Report-only to Enforced lifecycle, Secure Score optimization |

### Domain 3 — Plan and Implement Workload Identities (20–25%)

| Task | Title | Skills covered |
|---|---|---|
| 14 | [App Registration](notes/14-app-registration.md) | App registrations, redirect URIs, credentials |
| 15 | [Enterprise Applications](notes/15-enterprise-applications.md) | Enterprise app configuration, SSO |
| 16 | [Conditional Access — Enterprise App](notes/16-conditional-access-enterprise-app.md) | App-targeted CA policies |
| 17 | [App Roles & Group-based Access](notes/17-app-roles-and-group-based-enterprise-app-access.md) | App roles, group-based assignment |
| 18 | [User Consent & Admin Consent Workflow](notes/18-user-consent-and-admin-consent-workflow.md) | Consent settings, admin consent workflow |
| 23 | [Workload Identities](notes/23-workload-identities.md) | Service principals, managed identities |

### Domain 4 — Plan and Automate Identity Governance (20–25%)

| Task | Title | Skills covered |
|---|---|---|
| 11 | [PIM — Admin Role](notes/11-pim-admin-role.md) | PIM activation, eligible vs active assignments |
| 12 | [Access Reviews](notes/12-access-reviews.md) | Access review creation, monitoring, remediation |
| 13 | [Entitlement Management](notes/13-entitlement-management.md) | Catalogs, access packages, request policies |
| 25 | [Sign-in & Audit Logs](notes/25-sign-in-audit-logs.md) | Log analysis, filtering, troubleshooting |
| 26 | [Identity Secure Score](notes/26-identity-secure-score.md) | Score analysis, improvement actions |

### Assessment & Hardening

| Task | Title | Skills covered |
|---|---|---|
| 34 | [Tenant Security Assessment & Hardening](notes/34-tenant-security-assessment-and-hardening.md) | Secure Score and Maester baseline, break-glass audit, passkeys |
| 35 | [Entra ID Remediation by Feature](notes/35-entra-id-remediation.md) | Benchmark remediation, Conditional Access redesign, accepted risks |
| 36 | [Read-only MCP Connector](notes/36-entra-mcp-connector.md) | Delegated read-only access, PIM, location-scoped exceptions |

## Current Security Posture

| Metric | Value |
|---|---|
| Conditional Access | 18 policies: 17 enforced, 1 report-only; break-glass accounts excluded from all |
| Access | MFA for everyone, phishing-resistant passkeys for admins, country allow-list, high-risk sign-ins blocked |
| Privileged access | No standing admin roles except the break-glass accounts; everything else through PIM |
| Maester (Entra ID + Microsoft 365) | 177 passed, 37 failed (83 %); every open finding documented with its reason |

## Key Takeaways

- **A passing test is not a working control.** Several benchmark checks pass on configurations that protect nothing, and miss admins whose role comes through PIM.
- **Read the live configuration before trusting a note.** The all-users MFA policy had its trusted location in *Include* and applied to nobody.
- **Break-glass accounts are excluded from session limits too.** A forgotten browser window was a Global Administrator for a whole day; only a drill found it.
- **Report-only first, then the sign-in log, then enforce.** And give the log time: reading it too early gave wrong answers more than once.
- **Global Admin can't do everything.** Custom security attributes need their own roles.

## Author

**Pavel Dvořák** — [LinkedIn](https://www.linkedin.com/in/pavel-dvorak88) | [GitHub](https://github.com/DvorakPavel)
