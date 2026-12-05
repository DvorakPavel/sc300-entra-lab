# Task 34 – Tenant Security Assessment & Hardening

**Date:**
2026-12-05 – 2026-12-06

## Goal

Assess the lab tenant the way an external reviewer would, using automated tooling and a manual review. Then close what can be closed and document what stays open, with the reason it stays open. A green dashboard was not the target. The target was to find real gaps, fix them, and defend every remaining exception.

## Methodology

| Tool | What it measures | Why it was used |
|---|---|---|
| Maester | ~900 automated tests mapped to CISA SCuBA, CIS, NIST SP 800-53, DISA STIG and others | Broad, repeatable, framework-mapped baseline |
| Identity Secure Score | Microsoft's own weighted recommendations | The score Microsoft and most reviewers look at first |
| Manual review | Authentication methods per account, role assignments, CA exclusions | Covers what the tools skip by design |

The Maester baseline and the re-run used the same module version, the same account and the same connection parameters. Only the tenant configuration changed between the two runs. The two runs were written to separate output folders (`baseline` and `after-hardening`).

## Baseline

| Metric | Value |
|---|---|
| Identity Secure Score | 78.48% |
| Maester – overall | 40% of 265 scored tests (108 passed, 158 failed, 662 did not run) |
| Maester – failed by severity | High 45 · Medium 99 · Low 14 |
| Maester – Entra ID only | 49% (105 failed of 263) |

### Why the overall Maester number misleads

662 of the 928 tests did not run, because they target products this tenant does not have. Four of the top five findings were Intune Attack Surface Reduction rules, and there is no Intune in this tenant. The framework scores confirm this: ASD ISM, Essential Eight and the DISA STIG Intune benchmarks all sit at 0%, while CISA SCuBA reaches 39% and DISA STIG Entra ID 25%. The Entra ID figure is the meaningful one.

### Entra ID – strong and weak areas

| Area | Baseline | Comment |
|---|---|---|
| App consent and permissions | 0 failed of 19 | Consent restricted since Task 18 |
| Groups | 0 failed of 8 | |
| Identity Protection | 0 failed of 2 | |
| Password protection | 77% | |
| User and directory settings | 73% | |
| Device identity | 9 failed of 9 | No Intune, no managed devices |
| Privileged Identity Management | 12 failed of 16 | See Accepted risks |
| Conditional Access | 38 failed of 65 | Mostly break-glass exclusions |
| External identities | 6 failed of 8 | Guest settings |

## Key finding

**`lab-bg-admin-02` had Mobile phone as its only registered authentication method.**

One of the tenant's two emergency access accounts depended entirely on Microsoft-provided SMS. Microsoft retires that service for most users on 1 February 2027, and for Global Administrators and external users on 1 July 2027. After that date the account's only method would stop working. Microsoft states that users whose only MFA method is SMS or voice must register a passkey during sign-in before they can continue. For an emergency access account, that turns an emergency into an enrolment exercise.

**No tool flagged it:**

- **Identity Secure Score** listed both break-glass accounts as *Dismissed* under *Require multifactor authentication for administrative roles* (screenshot 03).
- **Maester** never evaluated them. Break-glass accounts are excluded from every Conditional Access policy, so CA-based tests do not see them.
- **The admin centre** showed the account as *Multifactor authentication capable: Capable*.

All three answered the question "does this account have a method?". The gap only appeared when asking "which method is it, and how long will it keep working?".

The pre-fix state was not captured before remediation, and it cannot be recaptured now. The finding is documented by the post-fix registration state (screenshot 10) and by this note.

## Remediation

### Authentication methods

- Passkey (FIDO2) enabled for **All users**, using the passkey profile `PASSKEY-Authenticator-Only`. The profile allows only the Microsoft Authenticator AAGUIDs for iOS and Android (screenshot 04).
- Passkeys registered on `lab-bg-admin-01`, `lab-bg-admin-02`, `lab-admin` and `lab-user-03`. Screenshot 10 shows all five passwordless-capable accounts: both break-glass accounts, both admin accounts and `lab-user-03`.
- **SMS and Voice call disabled tenant-wide** (screenshot 05).
- Observed side effect: disabling SMS and Voice also removed the system-created passkey profile from the September 2026 automatic passkey enablement. That profile had allowed registrations outside the AAGUID restriction.

### Conditional Access

| Policy | State | Configuration |
|---|---|---|
| `CA-Block-Device-Code-Flow` | On | All users (break-glass excluded) · All resources · Authentication flows: Device code flow and Authentication transfer · Block (screenshot 09) |
| `CA-All-Require-Phishing-Resistant-MFA` | Report-only | All users (break-glass excluded) · All resources · Require authentication strength: Phishing-resistant MFA (screenshot 06) |

### Access reviews

| Review | Scope | Settings |
|---|---|---|
| Review guest access across Microsoft 365 groups | Guest users in all M365 groups | Quarterly · 14 days · Auto-apply · If reviewers don't respond: **Remove access** (screenshot 11) |
| `AR-Privileged-Roles-Monthly` (PIM) | Global Administrator, Privileged Role Administrator, Exchange Administrator, SharePoint Administrator, Teams Administrator, Security Administrator · Users and Groups · All active and eligible assignments | Monthly · 14 days · No end date · Auto-apply · If reviewers don't respond: **No change** · Show recommendations: **Disabled** · Require reason on approval · Mail notifications and reminders (screenshot 12) |

Selecting six roles in PIM creates six separate reviews, one per role.

The guest review covers zero groups at the moment, because no Microsoft 365 group currently has guest members. The review runs anyway, so the first guest added to a group falls under it automatically.

**The privileged-role review was rebuilt once.** The first version was a quarterly review of Global Administrator and Privileged Role Administrator only. It failed the Maester test `CIS.M365.5.3.3` (*Ensure 'Access reviews' for privileged roles are configured*). The CIS benchmark requires a review of at least Global, Exchange, SharePoint, Teams and Security Administrator, recurring monthly or more often, lasting 14 days or less, with no end date, auto-apply enabled and *No change* on non-response. Maester also includes Privileged Role Administrator. The review was replaced with one monthly series covering all six roles, and the test now passes.

### Design decisions

**Tiered MFA enforcement, uniform registration.** Admins are enforced by `CA-Admin-Require-Phishing-Resistant-MFA` (On), which requires the custom strength `AS-Passkey-Authenticator-Only`. Everyone else is measured against the built-in Phishing-resistant MFA strength, in Report-only. The registration restriction, however, applies to everyone. Passkey profiles are evaluated independently, and a user can register a passkey if they are scoped into any assigned profile. A broader profile for All users would therefore also open registration for admins, because admins are part of All users. The tiering lives in Conditional Access, not in registration.

**Different non-response behaviour for the two access reviews.** For guests, standing external access should lapse when nobody confirms it, so non-response removes access. For privileged roles, automatic removal on non-response could strip a Global Administrator, so non-response changes nothing.

**Recommendations disabled on the privileged-role review.** Access review recommendations are based on sign-in activity over the last 30 days. Users who did not sign in get a recommended denial. Break-glass accounts are designed not to sign in, so the heuristic recommends denial for exactly the accounts that must never lose Global Administrator. Combined with auto-apply, a single *Accept recommendations* click would have removed both emergency access accounts. This is a deliberate deviation from the CIS benchmark, which asks for recommendations to be enabled. The Maester test does not evaluate this setting.

**`CA-Admin-Require-Phishing-Resistant-MFA` not extended to all users.** Phishing-resistant authentication is the baseline for privileged accounts and the target for everyone else. Instead of enforcing it tenant-wide, a measurement policy runs in Report-only.

**Secure Score not chased to 100%.** See Accepted risks.

## Results

### Maester – overall

Re-run on 5 December, after the main hardening changes (screenshot 07).

| Metric | Baseline | After | Change |
|---|---|---|---|
| Pass rate | 40% of 265 | 43% of 264 | +3 pp |
| Passed | 108 | 115 | +7 |
| Failed | 158 | 150 | −8 |
| High / Medium / Low | 45 / 99 / 14 | 43 / 94 / 13 | −2 / −5 / −1 |
| CIS | 28% | 34% | +6 pp |
| NIST SP 800-53 | 7% | 9% | +2 pp |

### Maester – Entra ID

| Metric | Baseline | 5 Dec re-run | 6 Dec final | Change |
|---|---|---|---|---|
| Pass rate | 49% | 52% | 53% | +4 pp |
| Failed | 105 of 263 | 97 of 263 | 95 of 263 | −10 |
| Conditional Access | 38 failed of 65 | 35 failed of 65 | 35 failed of 65 | −3 |
| Identity Governance | not recorded | 2 failed of 9 | 0 failed of 9 | — |
| Privileged Identity Management | 12 failed of 16 | 12 failed of 16 | 12 failed of 16 | 0 |
| External identities | 6 failed of 8 | 6 failed of 8 | 6 failed of 8 | 0 |
| Device identity | 9 failed of 9 | 9 failed of 9 | 9 failed of 9 | 0 |

The 5 December re-run resolved eight failures, all in Entra ID: three in Conditional Access and five in other Entra ID areas. Overall failures dropped by exactly eight as well, so nothing outside Entra ID changed. The 6 December run, after the privileged-role review was rebuilt, resolved two more in Identity Governance and changed nothing else (screenshot 08).

### Identity Secure Score

Identity Secure Score was not re-measured after hardening. None of the changes in this task target a scored recommendation that is still achievable. The remaining points are either tied to the break-glass exclusions or to the Insider Risk condition, which was deferred (see Accepted risks and Environment limitations). The baseline of 78.48% therefore stands as the tenant's score.

### Reading the results

A four-point gain in Entra ID is small, and that is the honest outcome. The most important change in this task, removing the single-method dependency of an emergency access account, is invisible to Maester, because Maester does not evaluate CA-excluded accounts. The tooling measured the routine improvements. The finding that mattered came from the manual review.

## Accepted risks

### Secure Score ceiling is about 88%, not 100%

| Recommendation | Points missing | Achievable? |
|---|---|---|
| Require MFA for administrative roles | 6.67 | No – both break-glass accounts are CA-excluded |
| User risk policy + Sign-in risk policy | 1.00 | No – same exclusions |
| Block legacy authentication | 0.57 | No – same exclusions |
| Ensure all users can complete MFA | 0.96 | Partly – demo accounts without registration |
| Insider Risk condition in CA | 5.00 | Yes – the only real gain, deferred (see Environment limitations) |

The Secure Score recommendation itself says, for emergency access accounts, *"do not change Conditional Access exclusions solely to improve this score"* (screenshot 03). The 8.24 points tied to the break-glass exclusions are permanently out of reach, which caps the score at roughly 87.5%.

### Other accepted risks

- **Break-glass accounts are excluded from all Conditional Access policies.** This is by design. They are now protected by an Authenticator passkey and are reviewed quarterly through the PIM access review.
- **Self-review on the privileged-role review.** The tenant has one administrator, so the reviewer approves his own Global Administrator assignment. The CIS benchmark expects a reviewer other than the administrator being reviewed, and in a real organisation that would be a second person.- **No change on non-response.** If the privileged-role review is ignored, access stays as it is. The review records the decision, it does not enforce one. This was chosen over the risk of losing a Global Administrator.
- **`CA-All-Require-Phishing-Resistant-MFA` stays in Report-only.** Enforcing it would lock out any user without an Authenticator passkey.

### Open items

- **PIM – 12 of 16 tests still fail.** Not analysed in this task. Some are expected to relate to the permanent Global Administrator assignments of the break-glass accounts, but each test needs reviewing individually.
- **External identities – 6 of 8 tests still fail.** Not analysed in this task. The guest settings from Task 19 need reviewing against the failing tests.

## Environment limitations

- **No Intune and no managed devices.** Device identity fails 9 of 9 and cannot be fixed here. 662 Maester tests did not run because their products are not connected.
- **No Microsoft Entra ID Governance add-on.** Access reviews scoped only to inactive users, machine-learning-assisted recommendations and access reviews of PIM for Groups all require Governance. The privileged-role review uses only P2 capabilities.
- **Insider Risk (Phase 3) deferred.** The Insider Risk condition needs Microsoft Purview Adaptive Protection, which assigns risk levels based on real user activity. Sixteen demo accounts generate none, so the policy would be configured but inert.
- **No hardware FIDO2 key.** Phishing-resistant authentication relies on cross-device passkeys in Microsoft Authenticator.

## Lessons learned

- Assessment tools check whether a method exists, not which method it is. The most serious gap in the tenant passed three independent checks.
- A CA exclusion removes an account from measurement as well as from enforcement. Break-glass accounts sit outside every CA-based test, so they need their own review rather than reliance on the dashboard.
- *Dismissed* in Secure Score is a decision taken at one point in time. It stays dismissed after the circumstances change, as they did when SMS retirement was announced.
- Retirement dates can differ by population. SMS retires for Global Administrators five months later than for everyone else, so one date does not fit every account.
- An overall Maester score mixes products that exist with products that don't. Scoping the result to Entra ID turned 40% into a number that actually describes this tenant.
- Access review recommendations are built for ordinary users. For emergency access accounts the 30-day sign-in heuristic points the wrong way, and with auto-apply that becomes a lockout risk.
- Passkey profiles are additive. Registration cannot be tiered by adding a broader profile, because any user covered by the broader profile can use it.
- A control that meets your own design can still fail a benchmark. The first privileged-role review was quarterly and covered two roles, while CIS expects monthly reviews of six. The benchmark also asks for recommendations to be enabled, which conflicts with protecting the break-glass accounts. A benchmark is a baseline to justify deviations against, not a script to follow blindly.
- Not every point of a security score should be won. Documenting why a recommendation stays open is part of the work, not a failure to finish it.

## Evidence

```text
evidence/task-34-tenant-security-assessment-and-hardening/
├── task-34-01-maester-baseline-summary-redacted.png
├── task-34-02-secure-score-before-redacted.png
├── task-34-03-admin-mfa-breakglass-dismissed-redacted.png
├── task-34-04-passkey-all-users-redacted.png
├── task-34-05-auth-methods-after-sms-off-redacted.png
├── task-34-06-ca-all-phishing-resistant-report-only-redacted.png
├── task-34-07-maester-after-summary-redacted.png
├── task-34-08-maester-after-entra-id-redacted.png
├── task-34-09-ca-block-device-code-flow-redacted.png
├── task-34-10-passwordless-capable-after-redacted.png
├── task-34-11-access-reviews-recurring-redacted.png
└── task-34-12-pim-role-reviews-redacted.png
```

Screenshots 01 to 03 record the baseline, including the Secure Score recommendation that listed both break-glass accounts as Dismissed. Screenshots 04 to 06 and 09 to 12 document the remediation. Screenshot 10 is the only record of the key finding's resolution, because the pre-fix state of `lab-bg-admin-02` was not captured before the change. Screenshot 07 shows the overall Maester summary from the 5 December re-run, and screenshot 08 the final Entra ID breakdown from 6 December, after the privileged-role review was rebuilt.
