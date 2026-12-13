# Task 35 – Entra ID Remediation by Feature

**Date:**
2026-12-06; Conditional Access, Microsoft 365 and final run 2026-12-12 to 2026-12-13

## Goal

Work through every failing Maester test in the Entra ID product, and in the second part of the task the Microsoft 365 organisation settings, one feature area at a time, fixing what can be fixed and documenting the rest with the reason it stays open. Each decision is judged as if the tenant were in production: the secure option wins unless it costs the business more than the risk it removes.

## Methodology

The baseline for this task is the Maester run of 6 December (`2026-12-06-before`): 93 failing tests in Entra ID, 54% pass rate. Every failure was read from the JSON report and sorted into three groups — a single tenant setting, a change needing design work, or an accepted deviation. Each feature area was then remediated and measured with its own Maester run, so the effect of each chapter is isolated.

| Feature area | Before | After |
|---|---|---|
| Device identity | 9 failed of 9 | 0 failed of 9 |
| External identities | 6 failed of 8 | 1 failed of 8 |
| Password protection | 3 failed of 14 | 0 failed of 14 |
| User and directory settings | 3 failed of 15 | 0 failed of 15 |
| Agent identities | 1 failed of 16 | 0 failed of 16 |
| Authentication methods | 9 failed of 32 | 5 failed of 32 |
| Applications | 5 failed of 11 | 1 failed of 11 |
| Privileged Identity Management | 12 failed of 16 | 3 failed of 16 |

## Device identity

Nine failures, all of them tenant settings rather than anything requiring Intune or enrolled devices. The defaults let any user join a device, gave every joining user local administrator rights on the device they joined, and gave every Global Administrator local administrator rights on every device.

| Setting | Before | After |
|---|---|---|
| Users may join devices to Microsoft Entra | All | Selected (`GRP-LAB-ADMINS`) |
| Maximum number of devices per user | 50 | 10 |
| Global administrator role is added as local administrator during join | Yes | No |
| Registering user is added as local administrator during join | All | None |
| Enable Microsoft Entra Local Administrator Password Solution (LAPS) | No | Yes |
| Restrict users from recovering the BitLocker key(s) for their owned devices | No | Yes |

Two settings were deliberately left alone. *Users may register their devices* is not evaluated by any test and restricting it would block personal-device registration scenarios. *Require multifactor authentication to register or join devices* stays off because the admin centre itself recommends handling that requirement in Conditional Access, which this tenant already does.

**Configured, not exercised:** the LAPS tenant switch alone does not rotate any password. It has to be paired with a client-side policy on each device that sets BackUpDirectory to Microsoft Entra ID, and only Entra joined or hybrid joined devices are supported. With no devices in the tenant, the setting is correct but unproven.

**Result:** 0 failed of 9.

## External identities

Six failures covering three independent questions: who may invite guests, where guests may be invited from, and what a guest can see once they arrive.

| Setting | Before | After |
|---|---|---|
| Guest user access | Limited access to properties and memberships of directory objects | Restricted to properties and memberships of their own directory objects |
| Guest invite settings | Member users and users assigned to specific admin roles | Only users assigned to specific admin roles |
| Collaboration restrictions | Deny invitations to the specified domains | Allow invitations only to the specified domains (`outlook.com`) |

The invite restriction does not centralise invitations onto administrators. Users holding the Guest Inviter role can still invite, so the capability is delegated through a role instead of being available to every member. That keeps the business able to onboard partners without a ticket.

Moving from a deny list to an allow list is the same reasoning applied to domains: a blocklist of bad domains is never complete, while an allow list states the domains the organisation has actually decided to work with. The cost is that adding a new partner domain becomes a deliberate step.

**Result:** 1 failed of 8. See Accepted risks.

## Password protection

Three failures, all about the smart lockout thresholds. The tenant was running a threshold of 10 failed attempts with a 120-second lockout.

| Setting | Before | After |
|---|---|---|
| Lockout threshold | 10 | 3 |
| Lockout duration in seconds | 120 | 900 |

The custom banned password list and password protection for Windows Server Active Directory were already enabled and were left untouched.

**What smart lockout already does.** Entra ID keeps separate lockout counters for familiar and unfamiliar locations, so an attacker hitting an account from an unknown address does not consume the attempts of the genuine user at their desk. The lockout period also lengthens automatically with repeated attempts, so a short base duration does not hand an attacker unlimited retries.

**What the thresholds cost.** A threshold of 3 means a user who mistypes a password twice and then leaves Caps Lock on is locked out for fifteen minutes. In an organisation of any size that converts directly into helpdesk volume, and it stops a password spray no earlier than a threshold of 5 would. The DISA STIG values exist for Department of Defense environments, where that trade is the right one.

**The decision.** This tenant uses 3 and 900 to meet the benchmark in full. In a production tenant with real users and no defence-sector obligation, the values would be 5 and 120, with the two DISA tests documented as a deliberate deviation and the reasoning above recorded next to them. Knowing which of the two situations applies is the point: a benchmark states a position, it does not know the organisation it is being applied to.

**Result:** 0 failed of 14.

## User and directory settings, Agent identities

Four failures across two feature areas, all of them properties of the same `authorizationPolicy` object in Microsoft Graph. None of them has a toggle in the Entra admin center, which is itself the lesson: a tenant can look fully configured in the portal and still carry defaults nobody has ever seen.

| Property | Before | After | Test |
|---|---|---|---|
| `allowedToUseSSPR` | true | false | EIDSCA.AP01 |
| `allowedToSignUpEmailBasedSubscriptions` | true | false | EIDSCA.AP05 |
| `blockMsolPowerShell` | false | true | MT.1185 |
| `defaultUserRolePermissions.allowedToCreateAgentIdentityBlueprints` | true | false | EIDSCA.AP15 |

**Self-service password reset for administrators.** Turning this off means a password reset on a privileged account becomes a deliberate act performed by another administrator rather than a self-service transaction. The cost is a dependency on a second admin being available; the tenant covers that with two emergency access accounts holding passkeys. In a single-admin organisation this trade would need rethinking, because the fallback would be a support call to Microsoft.

**Email-based subscriptions.** Self-service sign-up creates licences and identities that IT never provisioned and will not deprovision when the employee leaves. Blocking it costs one ticket when someone genuinely needs a product, and removes a class of shadow IT entirely.

**MSOnline PowerShell.** The module is retired and no longer receives security updates, so blocking it closes an unsupported administrative path. This is the only one of the four that cannot be flipped blind in production: existing licence and user-management scripts frequently still import MSOnline and will break. The order there is to inventory the scripts, port them to Microsoft Graph PowerShell, and block afterwards. This lab had already moved to Microsoft Graph PowerShell in Task 32, so nothing depended on it.

**Agent identity blueprints.** The default let any member user create agent identity blueprints. Restricting it is the same pattern Entra uses for application registration: deny by default, then grant through a role to the people who are supposed to do it. In an organisation investing in Copilot agents this is a real constraint rather than a formality, and the delegation step matters more than the restriction.

**Two Graph lessons from this chapter.** The agent identity property exists only in the beta endpoint, so the fix needed two separate calls: `PATCH /v1.0/policies/authorizationPolicy` for the three stable properties, and the beta endpoint for the fourth. Beta also returns the policy as a collection rather than a single object, so the write target there is `/beta/policies/authorizationPolicy/authorizationPolicy`. Patching the collection URL returns 405 Method Not Allowed, which is the API telling you the shape of the resource rather than refusing the change.

**Result:** User and directory settings 0 failed of 15, Agent identities 0 failed of 16.

## Authentication methods

Nine failures. Three settings closed four of them; the remaining five are deliberate.

| Setting | Before | After | Test |
|---|---|---|---|
| Allow use of Microsoft Authenticator OTP | Yes | No | CISA.MS.AAD.3.3, EIDSCA.AM02 |
| Microsoft Authenticator on companion applications | Enabled | Disabled | CIS.M365.5.2.3.10 |
| Temporary Access Pass – One-time use | False (Microsoft default) | True | EIDSCA.AT02 |

**Why the OTP code goes.** A six-digit code can be read aloud to an attacker on the phone. A push notification with number matching cannot be relayed the same way, because the number appears on the sign-in screen the caller does not control. The cost is offline sign-in: a code works without a data connection, a push does not. In this tenant passkeys cover that; in a production tenant the fallback is a Temporary Access Pass from the service desk.

**Why one-time Temporary Access Pass.** Left at the Microsoft default, a pass can be used repeatedly for its whole lifetime. One-time use means an intercepted pass is worth one sign-in at most. The cost is a second call to the service desk when a new starter burns their pass before finishing registration.

**Result:** 5 failed of 32.

### What stays open, and why

**Email OTP (CIS.M365.5.2.3.7, CISA.MS.AAD.3.5).** Both benchmarks want Email OTP disabled alongside SMS and voice. It stays enabled, because it is the last self-service recovery path a user has and the way an external collaborator without a Microsoft account redeems an invitation. Disabling it sends every forgotten password and every external invitation to the service desk.

That decision is worth stating in full, because the direction of travel makes it temporary. Microsoft lists the methods usable for self-service password reset as Authenticator push notifications, hardware and software OATH tokens, SMS, voice call and Email OTP. Passkeys and FIDO2 keys are not on that list at all. Once SMS and voice retire in 2027 and if Email OTP is removed as the benchmarks ask, what remains is Authenticator push and OATH tokens — and the strongest credential in the tenant cannot be used to recover an account.

The resolution is not a better self-service method. It is that password reset stops being the recovery event. In a passwordless tenant the user who loses their phone does not recover a password, they are issued a new credential: an identity check followed by a Temporary Access Pass from the service desk. Recovery moves back to a human on purpose, because a password recoverable by a code sent to an inbox is exactly as strong as that inbox. Email OTP stays here until SMS retirement actually lands, and the target state is TAP-based recovery rather than SSPR.

**FIDO2 attestation (EIDSCA.AF03).** Enforcing attestation removes the QR-code cross-device registration path on iOS, which is the only way a workstation without biometrics or a security key can register a passkey — the constraint already documented in Task 10. Enforcing it here would make passkey registration impossible on the lab's own hardware.

**FIDO2 key restrictions (EIDSCA.AF04).** AAGUID restrictions exist in this tenant, but in the passkey profile created in Task 34 rather than in the legacy FIDO2 configuration the test reads. The control is present; the test looks in the older location.

**Members who are not MFA capable (CIS.M365.5.2.3.4).** Twenty-one member users have no usable MFA method. This is the direct consequence of disabling SMS and voice in Task 34: users whose only registered method was a phone were left with nothing. The order was wrong. In production the sequence is to report on users whose only method is SMS, drive them onto Authenticator or a passkey, confirm coverage, and disable the old methods last. Entra provides the tool for the middle step — a registration campaign that prompts users to set up Authenticator at sign-in. In this tenant the finding cannot be closed, because the accounts are demonstration users who never sign in and so never see the prompt.

## Applications

Five failures, four of them about how applications authenticate themselves.

A client secret is a long string an application must store somewhere in order to use it, which means it ends up in configuration files, repositories, environment variables and chat messages. Unlike a user password there is nobody behind it to notice it has leaked, and by default it does not have to expire. Application management policies are the tenant-level control over that.

| Setting | Before | After | Test |
|---|---|---|---|
| Block password addition | Not configured | On | CIS.M365.5.1.5.3 |
| Restrict max password lifetime | Not configured | On, 180 days | CIS.M365.5.1.5.4 |
| Block custom passwords | Not configured | On | CIS.M365.5.1.5.5 |
| Restrict max certificate lifetime | Not configured | On, 180 days | CIS.M365.5.1.5.6 |

In the admin center these sit under Entra ID > Enterprise apps > Application policies. Each maps to a Graph restriction: Block password addition sets `passwordAddition` together with `symmetricKeyAddition`, Restrict max password lifetime sets `passwordLifetime` with `symmetricKeyLifetime`, Restrict max certificate lifetime sets `asymmetricKeyLifetime`, and Block custom passwords sets `customPasswordAddition`.

**Nothing in the tenant broke.** The restrictions govern the addition of new credentials, not the use of existing ones; token issuance for applications that already hold a secret is unaffected. The client secret created for `LAB-App-Registration-Test` in Task 14 continued to work.

**Why blocking secrets outright is defensible here.** Removing passwords as an option only makes sense if the alternatives are proven. This tenant had already done that work: certificate-based application authentication and a managed identity were both built and exercised in Task 23. The policy therefore closes a path the tenant no longer needs rather than one it still depends on.

In production the same change needs scoping before it is enabled tenant-wide, because plenty of SaaS integrations still only support a client secret. The policy supports "All applications with exclusions" and "Select applications" for exactly that reason, and the honest order is to inventory which applications hold secrets, migrate what can be migrated, exclude what cannot, and then enforce.

**Result:** 1 failed of 11.

### What stays open, and why

**Explicit assignment for high-privilege first-party applications (MT.1186).** Nine Microsoft-published applications, including Microsoft Azure PowerShell and Azure CLI, do not require a user to be assigned before they can be used. Turning on "Assignment required" for them would mean only assigned users could run those tools.

That change was not made, and the reason is operational rather than philosophical: those applications are how the tenant is administered and how Maester itself connects. Enabling the requirement without assigning an administrator first removes the tooling needed to undo it. The sequence that makes it safe is to assign the administrator group to each application, confirm that `Connect-MgGraph` and `Connect-Maester` still work, and only then enable the requirement one application at a time. That is a task in its own right, and it is recorded here as outstanding rather than accepted.

## Privileged Identity Management

Twelve failures, covering three separate problems: standing privilege, no approval on activation, and no alerting when privileged roles move.

### Telling the tool what an emergency account is

Two of the tests reported five permanent Global Administrator assignments, including both break-glass accounts. Maester supports this case directly through the `EmergencyAccessAccounts` setting in `maester-config.json`, which was empty. Filling it in changed no tenant setting; it corrected the baseline the tool was measuring against, and the break-glass accounts began reporting as emergency access candidates rather than findings. Several Entra recommendation tests cleared at the same time, because break-glass accounts were the only users failing them.

### Approval on activation

| Role | Setting | Value |
|---|---|---|
| Global Administrator | Require approval to activate | Yes, approver `lab-admin` |
| Privileged Role Administrator | Require approval to activate | Yes, approver `lab-admin` |

Activation settings apply to the transition from eligible to active. Break-glass accounts hold permanent active assignments and never perform that transition, so the approval requirement does not touch them. That distinction was verified in the tenant before the change was saved, by confirming both accounts sit under Active assignments rather than Eligible.

### Alerting on privileged role changes

Notifications were enabled for eight roles: Global, Privileged Role, User, Exchange, SharePoint, Application, Cloud Application and Hybrid Identity Administrator. Each role has three notification groups — assignment as eligible, assignment as active, and activation — and an additional recipient was added to every one of them.

This is the control that blocks nothing and matters most. An attacker who grants themselves a privileged role does not generate an error; they generate an email.

The approach was tested on two roles before the remaining six were configured, by running the single test `CISA.MS.AAD.7.7` and confirming Global Administrator and Privileged Role Administrator had dropped out of the failure list. The benchmark documentation does not state what the test considers sufficient, so verifying on a sample avoided eighteen speculative edits.

### Removing standing privilege

| Principal | Role | Before | After |
|---|---|---|---|
| `Pavel_Lab` | Global Administrator | Permanent active | Permanently eligible |
| `Pavel_Lab` | User Administrator | Active until Apr 2027 | Permanently eligible |
| `lab-user-03` | Identity Governance Administrator | Permanent active | Permanently eligible |

Eligible assignments were made permanent rather than time-bound. A time-bound eligible assignment expires, and in a tenant with one administrator an expiry would leave nobody able to activate the role. The benchmark asks for assignments to be eligible rather than active; it does not ask for the eligibility itself to expire.

The activation path was exercised end to end before any standing assignment was removed: request raised by `Pavel_Lab`, approval granted by `lab-admin`, role activated for an eight-hour window.

### Four things PIM enforces that are worth knowing

- **A role already held permanently cannot be activated.** Attempting it returns "The Role assignment already exists", which forces the removal of the standing assignment before the just-in-time path can be tested. The safe order is therefore to create the eligible assignment, keep an emergency account signed in, remove the standing assignment, and activate immediately.
- **An administrator cannot remove their own role assignment.** PIM returns "You cannot update self assignment for this role" and requires another administrator. This is a deliberate guard against an admin cutting off their own access, and it is the one point in this task where an emergency access account had to be used to perform an action. In production that would be a second administrator account rather than a break-glass account.
- **An assignment cannot be removed within five minutes of being created.** The portal reports "The Active duration is too short".
- **An approver does not need a privileged role.** `lab-admin` holds no directory role and could still open Approve requests and grant the activation.

**Result:** 3 failed of 16.

### What stays open, and why

**Permanent active assignments for break-glass accounts (CISA.MS.AAD.7.4, DISA.V-270335).** Both tests report the two emergency access accounts as holding Global Administrator without expiration. Neither test reads the emergency account list, so the only way to make them pass is to remove the permanent assignment — which is the same as not having break-glass accounts at all. An emergency account that needs activation, approval or renewal is not available during the emergency it exists for. This is accepted deliberately and is the clearest example in the tenant of a benchmark that cannot distinguish a gap from a design.

**Stale privileged accounts (MT.1029).** `lab-bg-admin-01` and `lab-user-03` had not signed in for 30 days. Both were signed in to clear the finding, which was verified interactively rather than captured as evidence. The test reads a PIM alert rather than the sign-in log, so the result is expected to clear on the next alert refresh rather than immediately. The underlying point is sound: an account holding privilege that nobody ever uses is an account nobody would notice being used.

## Microsoft 365 organisation settings

The scope widened here from Entra ID to the Microsoft 365 product, because its failures are tenant-wide settings in the same identity boundary: who can bring new apps, storage and licences into the organisation, and how long an unattended browser session stays open. Five tests failed in the morning run of 12 December (`2026-12-12-ca-before`); four were fixed, one stays open.

| Setting | Before | After | Test |
|---|---|---|---|
| Let users access the Office Store | On | Off | CIS.M365.1.3.4 |
| Let users start trials on behalf of your organization | On | Off | CIS.M365.1.3.4 |
| Let users open files stored in third-party storage services in Microsoft 365 on the web | On | Off | CIS.M365.1.3.7 |
| Idle session timeout | Not configured | 3 hours | CIS.M365.1.3.2 |
| Public Microsoft 365 groups | 8 | 0 | CIS.M365.1.2.1 |

**User owned apps and trials.** A trial or an add-in a user acquires on their own creates access to company data and licences that IT never approved and will not remove at offboarding. This is the same reasoning as blocking email-based subscriptions in the User settings chapter: deny by default, and let an administrator add what the business actually needs, centrally, through Integrated apps. The cost is a ticket when someone genuinely needs a trial.

**Third-party storage.** When Office on the web opens files straight from Dropbox, Box or Google Drive, company documents live in storage the tenant does not govern: no DLP, no retention, no sensitivity labels, no audit trail. With the setting off, the web apps work only against OneDrive and SharePoint. A partner's Dropbox file has to be downloaded and uploaded first, which is friction, not a stop.

**Idle session timeout.** The control has two halves. The timeout itself is an organisation-wide setting in the Microsoft 365 admin center and cannot be scoped to users or groups. A Conditional Access policy with *Use app enforced restrictions* limits where it triggers. `CA-O365-Browser-App-Enforced-Restrictions` follows Microsoft's configuration for this case: All users except the two emergency access accounts, Office 365 as the target, client apps limited to Browser, and the session control enabled. The timeout affects only web apps, never the desktop or mobile clients, and users who chose *Stay signed in*, or who sign in from a compliant or joined device, are not signed out. It also silently does nothing in a browser that blocks third-party cookies, which is worth knowing before anyone relies on it.

**Public groups.** Anyone in the organisation can join a public Microsoft 365 group and read everything in it. All eight were Microsoft demo groups and were switched to Private in one pass with Microsoft Graph PowerShell (`Update-MgGroup -Visibility Private`); the change is recorded in the audit log as `IsPublic` going from true to false.

**Result:** 1 failed of the 9 evaluated Microsoft 365 tests, down from 5.

### What stays open, and why

**New groups are public by default.** A Microsoft 365 group created without a visibility value is Public, so the test will fail again the first time someone creates a team. The durable fix is to restrict who can create Microsoft 365 groups, which takes self-service Teams creation away from users. That trade is not worth making by default and is left as a decision for an organisation that has a reason to make it.

**Self-service purchase.** *Self-service trials and purchases* is a separate control from the trial setting above and is not evaluated by any test. It closes the same shadow-IT path with a credit card instead of a trial and belongs on the same review list.

**Administrative accounts with full licences (CIS.M365.1.1.4).** See the Roles section.

**Application enforced restrictions (MT.1019).** This test and CIS.M365.1.3.2 describe the same policy in two shapes that exclude each other. CIS requires the client apps condition to be Browser only, matching Microsoft's idle session timeout guidance. MT.1019 requires the policy to apply to all client apps, matching the generic template. One policy cannot pass both, and a second policy written only to satisfy the other test would enforce nothing, because SharePoint still grants full access to unmanaged devices. The test stays red as a conflict between definitions rather than a missing control.

### A regression the re-run caught

The measurement run after this chapter turned two previously green tests red: CIS.M365.5.3.1 and ASD.ISM-1649. Neither is a Microsoft 365 test. Between the two runs, the Global Administrator assignment of `lab-bg-admin-01` had been changed from permanent to time-bound, ending in June 2027. Maester only treats an emergency access account as such when its assignment has no end date, so it reported the account as standing privilege.

The test result was the smaller problem. A time-bound assignment on a break-glass account is the same failure mode as the key finding of Task 34: half of the emergency access capability would have expired quietly, months later, with nothing to flag it. The assignment was set back to permanent and verified in the tenant. The point is that a check made green by tool configuration (`EmergencyAccessAccounts`) can be undone by one change in the tenant, and only a re-run shows it.

## Conditional Access

The largest feature area: 34 failed of 65 in the morning run of 12 December. Before any change, the live configuration of all fourteen policies was read directly from the tenant rather than trusted from earlier notes, and every change below was verified the same way after saving. Each step was measured with a run of only the tests it targets, so a result can be traced to a single change. Both emergency access accounts stay excluded from every policy.

### Sign-in risk requires fresh MFA

| Policy | Setting | Before | After | Test |
|---|---|---|---|---|
| `CA-Risk-SignIn-Require-MFA` | Session > Sign-in frequency | Not configured | Every time | CIS.M365.5.2.2.7 |

Without *Every time*, a medium- or high-risk sign-in could be satisfied by an MFA claim the session already carried. That is exactly the case the policy exists for: an attacker replaying a stolen session after an adversary-in-the-middle phish already holds a claim. *Every time* forces a fresh MFA inside the risky sign-in itself, which matches Microsoft's own configuration for this policy. Nobody notices it unless their sign-in is scored as risky.

**Configured, not exercised:** the developer tenant generates no real risk detections, so the policy has not been triggered.

**Result:** CIS.M365.5.2.2.7 passed.

### Phishing-resistant MFA for every administrative role

| Policy | Setting | Before | After | Test |
|---|---|---|---|---|
| `CA-Admin-Require-Phishing-Resistant-MFA` | Users > Directory roles | 4 roles | 16 roles | CIS.M365.5.2.2.5, CIS.M365.5.2.2.1 |

The policy covered Global, User, Helpdesk and Intune Administrator. It did not cover Privileged Role Administrator, which can grant any role, Conditional Access Administrator, which can switch this policy off, or Privileged Authentication Administrator, which can reset an administrator's methods. Any of those roles was a way around the passkey requirement built in Task 10. The twelve roles the CIS benchmark lists were added; Intune Administrator stays although CIS does not require it.

`GRP-LAB-ADMINS` stays in the policy. Directory role targeting only covers active assignments, so an administrator holding a role as PIM-eligible would sign in without the passkey and then activate it. The group is what closes that gap.

Before the change, every holder of the added roles was checked in the tenant: the only one was `lab-claude-reader` with Global Reader, already a member of `GRP-LAB-ADMINS` with a registered passkey, so nobody could be locked out. In production the order matters: every helpdesk and password administrator needs an Authenticator passkey before this change, not after it.

**Result:** CIS.M365.5.2.2.5 and CIS.M365.5.2.2.1 passed.

**What stays open:** CISA.MS.AAD.3.6. The test's source code only accepts an authentication strength named exactly *Phishing-resistant MFA*, the built-in one. `AS-Passkey-Authenticator-Only` is stricter, because it allows only the Microsoft Authenticator AAGUIDs, but the test cannot read a custom strength. Going back to the built-in strength would make the test pass and the control weaker.

### MFA for all users, everywhere

| Policy | Setting | Before | After | Tests |
|---|---|---|---|---|
| `CA-Require-MFA-All-Users` | Network | Include `LAB-Trusted-Office-Network` | Not configured | CIS.M365.5.2.2.2, ASD.ISM-1504, DISA.V-270233, DISA.V-267341 |

**The finding.** The baseline MFA policy had its named location in *Include*, not *Exclude*. It required MFA only for sign-ins from the one trusted IP address and from nowhere else, the opposite of what Task 22 intended and of what its note and screenshot describe. The location also no longer matched the lab's current public IP, so in practice the policy applied to nobody. Administrators were still covered by their own policy and the HR pilot group by `CA-Pilot-HR-Require-MFA`, but every other user could sign in from the internet with a password alone.

Nobody noticed because the person testing the tenant was always an administrator and always got an MFA prompt, from a different policy. Maester reported the policy only as *locations are limited*; the inversion was found by reading the live configuration.

**The gap, demonstrated.** A sign-in as `lab-user-06`, a finance user with no registered method, succeeded to OfficeHome with *single-factor authentication*, and the sign-in log showed `CA-Require-MFA-All-Users` as *Not applied* because the location condition was not met (screenshot 27). The registration screen the user saw on the way in offered *Skip setup*: it was the self-service password reset registration prompt, a reminder rather than a control.

**The fix.** The network condition was removed, so the policy applies to all users, all resources, from every location. After the change the same user was stopped with error 50072, *you must enroll in multi-factor authentication*, and the sign-in log showed the policy as *Failure*, which here means it applied and the user could not yet satisfy it (screenshot 28). Registration was deliberately not completed: an unmanaged method on a demo account adds nothing, and the account is reused later to demonstrate onboarding with a Temporary Access Pass.

A trusted-location exemption from MFA belongs to a time when being in the office meant being trusted. With hybrid work and token theft that assumption no longer holds, and the cost of removing it is close to zero: after one MFA the session carries the claim, so office users see no more prompts than before.

**Two lessons from verifying it.** The first sign-in after saving, 26 seconds later, was still evaluated against the old policy; a Conditional Access change needs a few minutes before it is tested. And the sign-in log itself arrived with a delay of several minutes, long enough to draw a wrong conclusion from an empty result. A change is verified from the log entry of a sign-in made after propagation, not from what the browser shows.

**Result:** all four tests passed.

### Session lifetime, split by persona

| Policy | Users | Sign-in frequency | Persistent browser | State | Test |
|---|---|---|---|---|---|
| `CA-Session-Management-All-Users` (was `CA-Session-Management`) | All users | 7 days | Not configured | Report-only → On | CIS.M365.5.2.2.13 |
| `CA-Admin-Session-Management-4h` (new) | 16 admin roles + `GRP-LAB-ADMINS` | 4 hours | Never persistent | On | CIS.M365.5.2.2.4 |

The original session policy from Task 29 applied *Every time* and *Never persistent* to every user. Switched on, it would have asked everyone to sign in again on every access and after every browser restart, which is why it had sat in Report-only since. It was protecting nobody and could not be enabled as it stood.

The fix was to stop asking one policy to serve two audiences. Ordinary users get a seven-day ceiling: a stolen refresh token stops working within a week instead of riding the 90-day rolling default, at the cost of one sign-in a week, and the *Stay signed in* prompt is left as it is. Administrators get a separate, stricter policy: a stolen admin session is usable for four hours at most and does not survive a closed browser, at the cost of a passkey prompt roughly twice a working day. Where both policies apply to an administrator, the stricter one wins. The admin policy targets the same sixteen roles as the phishing-resistant MFA policy plus `GRP-LAB-ADMINS`, for the same reason: role targeting alone misses PIM-eligible administrators.

Splitting by audience also makes each policy testable on its own and readable in a sign-in log. The existing policy was renamed because its old name said neither whom it applied to nor what it did.

**Result:** CIS.M365.5.2.2.4 and CIS.M365.5.2.2.13 passed.

### Security info registration, and onboarding with a Temporary Access Pass

| Policy | Setting | Before | After | Tests |
|---|---|---|---|---|
| `CA-Protect-Security-Info-Registration` | State | Report-only | On | MT.1011, CIS.M365.5.2.2.10 (both stay red, see below) |

**Why it matters.** Without this policy, an attacker holding only the password of an account that has no MFA method can register their own Authenticator and own the account from then on, MFA included. The policy requires MFA for the *Register security information* user action, for all users except guests and the two emergency access accounts.

**Why it was enabled as it stood.** Microsoft's template exempts trusted locations, so registration needs MFA only off the corporate network. This policy has no location condition and requires MFA for registration everywhere. That is stricter than the template, and in this tenant it is the only sensible choice: the single trusted named location was an outdated home IP address. MT.1011 stays red because it looks for the template's trusted-location exclusion; CIS.M365.5.2.2.10 stays red because it requires a compliant device, which needs Intune.

**The obvious consequence, and the answer to it.** A new user with no method cannot register one, because registering needs MFA and they have nothing to satisfy it with. That is intended. The way in is a Temporary Access Pass issued by the service desk, which satisfies the Conditional Access MFA requirement. This is the recovery and onboarding model described in the Authentication methods chapter, and here it was exercised end to end on `lab-user-06`, a user with no registered method:

1. **Blocked without a pass.** A sign-in with the password ended with error 53010, *Cannot configure multi-factor authentication methods because the organization requires this information to be set from specific locations or devices*, and the sign-in log showed `CA-Protect-Security-Info-Registration` as *Failure* (screenshot 31). The wording about locations and devices is Microsoft's generic text for this error; the policy requires neither.
2. **Pass issued.** An administrator issued a Temporary Access Pass. The audit log records it as single-use with a lifetime of one hour, and records it changing to *Used* at the moment of sign-in (screenshot 33).
3. **Registration allowed.** Signed in with the pass, the user registered Microsoft Authenticator with push notifications, and the sign-in log showed `CA-Protect-Security-Info-Registration` and `CA-Require-MFA-All-Users` as *Success* (screenshot 32). Self-service password reset then asked for a second method and the user registered an email address, a live example of email OTP still being the self-service recovery path the Authentication methods chapter describes.

Passkey registration was not attempted. For a user in scope of self-service password reset, a browser sign-in with a pass lands in interrupt-mode combined registration, which Microsoft documents as not supporting FIDO2 or phone sign-in registration. The registration wizard also failed once with a generic *BadRequest* immediately after the pass was entered; the session was still valid and registration completed from `mysignins.microsoft.com`.

**Result:** the control works as designed; both tests that evaluate it stay red for the reasons above.

### Unknown and unsupported device platforms

| Policy | Users | Platforms | Grant | State | Test |
|---|---|---|---|---|---|
| `CA-Block-Unknown-Device-Platforms` (new) | All users except emergency access | Include any; exclude Windows, macOS, iOS, Android | Block | Report-only → On | MT.1015 |

Conditional Access reads the device platform from the client's user agent. A client that reports no platform, or an unusual one, falls outside every platform-scoped control; tools and scripts that do not bother to disguise themselves are exactly that kind of client. Following Microsoft's guidance, everything is blocked except the platforms the organisation actually uses: Windows for the admin workstation, iOS and Android because the Authenticator passkey profile allows both, and macOS because an external reviewer is expected to assess the tenant from a Mac. Linux and anything unidentified stay blocked.

This is a supporting control, not a primary one. A user agent can be spoofed, and an attacker presenting as Windows passes it; MFA is what stops them. Its value is in removing the clients that do not try.

**Report-only first.** The policy ran in Report-only before it was enabled, and the sign-in log was checked for its effect: eleven Windows sign-ins by the daily administrator, including service-to-service calls whose own user agent reported Linux, were all *Report-only: Not applied* because the platform was excluded (screenshot 34). Entra evaluates such calls against the platform of the original browser session, not the calling service, which is also why the Claude connector's server-side token refreshes are seen as Windows.

**A mistake caught before it mattered.** As first created, the policy excluded `lab-bg-admin-02` and `lab-claude-reader` instead of both emergency access accounts. The policy overview shows only *specific users excluded*, so the error was invisible in the portal and was found by reading the policy's exclusions from the audit log. It was corrected while still in Report-only. Exclusions are verified by their object IDs, not by a summary line.

**Result:** MT.1015 passed (screenshot 35). The test only checks that an enabled policy blocks with *All* platforms included; it does not look at the exclusions, so a policy excluding every platform would pass it too.

### Terms of use for every member, and retiring the HR pilot

| Policy | Change | Before | After | Test |
|---|---|---|---|---|
| `CA-Pilot-HR-Require-MFA` | Deleted (soft delete) | On, `GRP-LAB-HR` | — | MT.1035 |
| `CA-Require-Terms-of-Use` | Users | `GRP-LAB-HR` | All users; exclude guests and external users, and the emergency access accounts | MT.1035 |

**Why it matters.** A Conditional Access policy scoped to a group is only as strong as the control over that group's membership. `GRP-LAB-HR` is an ordinary security group: anyone who can manage its members (a Groups or User Administrator, or an owner of the group) decides who the policy applies to, without touching Conditional Access at all. MT.1035 flags exactly this: every group referenced by an enabled or report-only policy must be either role-assignable or in a restricted management administrative unit, so that only privileged roles can change it. As an exclusion the same weakness is worse: adding an account to the group would take it out of the policy.

**Why removing the group, not protecting it.** Both policies that still referenced the group had outlived the reason for targeting it. The HR MFA pilot from Task 06 had been fully superseded since `CA-Require-MFA-All-Users` started applying to everyone (see *MFA for all users, everywhere*), so it enforced nothing the broad policy did not. It was deleted rather than switched off: a disabled policy is clutter that a later reader has to explain and that can be switched back on without the context of why it was retired. Deletion is not final either: the policy went into a soft-deleted state that the portal can restore, and the audit log kept its full configuration. The acceptable use policy had been piloted on HR in Task 21 and was meant for everyone; it now applies to all members. Guests are excluded because the terms are written for the organisation's own members, and an external reviewer is expected to sign in as a guest.

The remaining group in Conditional Access, `GRP-LAB-ADMINS`, is role-assignable and therefore already protected.

**Seen working.** The first sign-in by the daily administrator after the change was interrupted with error 50158 and `CA-Require-Terms-of-Use` as *Failure*, which is the redirect to the terms, not a rejection; after acceptance the next sign-ins showed the policy as *Success* (screenshot 37). The policy assignment is in screenshot 36.

**Result:** MT.1035 passed.

### Country allow-list instead of a country block-list

| Object | Change | Detail |
|---|---|---|
| `LAB-Allowed-Countries` | New country location | Czechia only, resolved by IP address, unknown countries not included |
| `LAB-Trusted-Office-Network` | Updated | Stale home IP replaced with the current one; stays trusted |
| `LAB-Anthropic-Connector` | New IP location, not trusted | Anthropic's published outbound ranges `160.79.104.0/21` and `153.61.208.0/20` |
| `GRP-LAB-Travel-Exception` | New role-assignable group, empty | Members added only for the duration of a trip |
| `CA-Block-Outside-Allowed-Countries` | New, Report-only → On | All users except emergency access, `lab-claude-reader` and the travel group; any location except the allowed countries and the trusted network; Block |
| `CA-Block-Claude-Reader-Outside-Allowed-Locations` | New, Report-only → On | `lab-claude-reader` only; any location except the allowed countries and the Anthropic ranges; Block |
| `CA-Block-Untrusted-Countries` | Deleted (soft delete) | Blocked China, North Korea and Russia; superseded |

The named locations are in screenshot 38, the two policies in screenshots 39 and 40.

**Why it matters.** The Task 22 policy blocked three countries and let the rest of the world in. An attacker holding a password picks a VPN exit anywhere else and is not slowed down at all. An allow-list inverts the default: sign-in is possible only from the country the organisation actually works from, and everything else, the three original countries included, is blocked. Like the platform block, it is a supporting control: a VPN with a Czech exit passes it and MFA is what stops that attacker. What it removes is the large volume of opportunistic sign-in attempts from abroad.

**The exception path.** People travel. Instead of loosening the policy, a traveller is added to `GRP-LAB-Travel-Exception` for the trip and removed afterwards. The group is role-assignable, so only a privileged role can change its membership; an ordinary group used as an exclusion would let anyone with group management rights take an account out of the policy, which is the weakness MT.1035 checks for.

**The connector's exception, and why it is not "allow the US".** The Claude connector reads this tenant as `lab-claude-reader`. Signing it in happens in the administrator's browser in Czechia, but the token exchange and every later token refresh are done by Anthropic's servers, and the sign-in log places those requests in San Francisco. A Czech-only rule would cut the connector off. Allowing the United States for everyone would fix that and undo most of the policy, because US VPN and cloud exits are the cheapest an attacker can buy. The exception was instead scoped twice: the main policy excludes only `lab-claude-reader`, and a second policy holds that account to Czechia plus the two IP ranges Anthropic publishes as its outbound addresses. A stolen token for the account is useless from any other address.

**Report-only first, and how the US path was tested.** Both policies ran in Report-only and were checked in the sign-in log before being enabled. Reconnecting the connector produced two records one second apart: the interactive sign-in from the browser in Prague, and a non-interactive token request from `160.79.106.x` in San Francisco. All three cases came out as intended: the administrator's Czech sign-in was *Report-only: Not applied* for the allow-list because Czechia is excluded (screenshot 41), and the connector's US token request was *Report-only: Not applied* for its own policy because the Anthropic range is excluded (screenshot 42). Only then were both policies switched on (screenshot 43) and the old block-list deleted.

**What the test rewards, and what it does not.** CIS.M365.5.2.2.15 as Maester implements it passes only if the blocking policy excludes an IP location marked as trusted; country locations carry no trust flag and do not count. Excluding the trusted network adds nothing to security here, since that address is in Czechia anyway; it is there because the test asks for it, and it is recorded as such. The trusted network is a residential address that changes from time to time, so it will go stale again; when it does, nothing breaks, because the country exclusion covers it.

**Result:** CIS.M365.5.2.2.15 passed; MT.1035 stayed passed.

### Blocking high-risk sign-ins

| Policy | Users | Condition | Grant | State | Test |
|---|---|---|---|---|---|
| `CA-Risk-SignIn-Block-High` (new) | All users except emergency access | Sign-in risk: High only | Block | On | CISA.MS.AAD.2.3 |

**Why block at high, when medium and high already require MFA.** `CA-Risk-SignIn-Require-MFA` asks for fresh MFA on every medium or high-risk sign-in, which lets a legitimate user clear the risk themselves. That is the right default, and Microsoft prefers it to blocking. It has one gap: most users here approve sign-ins with Authenticator push, and an adversary-in-the-middle phishing proxy relays that approval along with the password. A high sign-in risk is the strongest signal Identity Protection gives, false positives at that level are comparatively rare, and blocking is the only response such a proxy cannot pass. Where both policies apply, block wins; medium risk still gets MFA.

Medium risk is deliberately not blocked, so CIS.M365.5.2.2.8 stays red: at medium, false positives such as a VPN or an unfamiliar location would lock out real users who have no way to recover on their own, and MFA covers that level well enough. A user blocked at high risk has to contact the service desk, where an administrator reviews the risky sign-in and dismisses or confirms it.

**Enabled without a Report-only phase.** Every other new policy ran in Report-only first. This one was not, because Report-only would have shown nothing: genuine high-risk sign-ins do not occur in a lab, so there would be no records to read. The configuration was checked instead: the sign-in risk panel shows only *High* selected (screenshot 47), and the policy read back from the tenant matches it. The technical connector account is not excluded: a high-risk sign-in on an account that can read the whole tenant should be blocked. Read back from the tenant, the policy targets all users except the two emergency access accounts, with sign-in risk *High* as its only condition.

**Result:** CISA.MS.AAD.2.3 passed.

## Licences and standing roles

### Licences on accounts that do not use them

| Account | Before | After |
|---|---|---|
| `lab-bg-admin-01`, `lab-bg-admin-02` | Microsoft 365 E5 Developer, every service enabled, mailbox included | No licence |
| `lab-claude-reader` | Microsoft 365 E5 Developer, every service enabled, mailbox included | Same licence, only Microsoft Entra ID P1, Microsoft Entra ID P2 and Azure Multi-Factor Authentication enabled |

**Why.** A licence gives an account a mailbox, Teams, OneDrive and the Office apps. None of that helps an emergency access account do its one job, and Microsoft's guidance for those accounts asks for a cloud-only, `onmicrosoft.com`, Global Administrator account without saying anything about licences. What the licence did add was an address that receives mail nobody reads, which is a phishing target on the most powerful account in the tenant. The emergency access accounts therefore have no licence at all.

The connector's technical account is different. It holds Global Reader as a PIM-eligible role, and Microsoft requires Entra ID P2 or ID Governance licences for users with eligible assignments; it is also in scope of several Conditional Access policies, which are a P1 feature. It keeps the Entra ID services and nothing else, so it has no mailbox either.

**What stays open.** CIS.M365.1.1.4 checks the licence *product*, not the enabled services, and accepts only standalone Entra ID P1 or P2 licences on administrative accounts. A trimmed E5 does not satisfy it, and the developer tenant has no standalone Entra ID licence to assign instead. The daily administrator `Pavel_Lab` keeps a full E5 for the reasons already given under accepted risks, so this test and ASD.ISM-1175 stay red because of that account. No screenshots were taken for this change; the before and after state was read from the directory.

The break-glass drill on 13 December confirmed that the change costs nothing: `lab-bg-admin-01`, now without a licence, signed in to the Azure portal with its Authenticator passkey and no Conditional Access policy applied (see *Break-glass drill* below).

### Standing roles on the daily administrator

| Role | Before | After |
|---|---|---|
| Attribute Assignment Administrator | Permanently active since Task 30 | Eligible, expires after 90 days |
| Attribute Definition Administrator | Permanently active since Task 30 | Eligible, expires after 90 days |
| Global Administrator | Eligible, no end date | Eligible, ends 19 February 2027 |

Every other administrative role on `Pavel_Lab` was already eligible through PIM. The two custom security attribute roles were the exception: they were assigned permanently in Task 30, which needed them because Global Administrator has no access to custom security attributes by default, and were never moved to PIM afterwards. A stolen session for the account could change attribute values or definitions without an activation. They are now eligible, and the Attribute Assignment Administrator role settings no longer allow permanent assignments, active or eligible, with 90 days as the maximum.

This changes nothing in Maester: Microsoft does not mark either role as privileged, so the tests for permanent privileged assignments do not look at them. It was done for consistency, so that "no standing administrative access" holds without an exception.

The Global Administrator eligibility now has an end date. When it lapses, the daily administrator can no longer activate the role and administration falls back to the emergency access accounts; the assignment has to be extended before then.

### Break-glass drill

Microsoft asks for regular drills that prove the emergency access accounts can still sign in and administer the tenant, at least every 90 days and after changes. This task changed three things that touch them: their licences were removed, and three new Conditional Access policies were added from which they are excluded.

The first attempt proved nothing. The portal signed in without asking for any credential, and the sign-in log recorded the first factor as *satisfied by a claim in the token*. The log showed why: `lab-bg-admin-01` had a portal session that had been open all day, with sign-ins every few hours since noon. Because emergency access accounts are excluded from every policy, none of the session limits applied to it, so an unlocked browser was a Global Administrator without any prompt. Revoke sessions ended it; seconds later the forgotten window tried to refresh its tokens and was refused.

The drill was then repeated from a clean private window. The sign-in log shows the result the drill is meant to produce: a fresh authentication with the account's own device-bound passkey in Microsoft Authenticator, recorded under Authentication details, and every Conditional Access policy, the new ones included, *Not applied* for an account without a licence. Screenshot 44 shows that sign-in with its Conditional Access results, above the trail of the all-day session that the first attempt uncovered.

## Results

The final run was made on 13 December at 01:02, limited to the two products in scope, Entra ID and Microsoft 365 (screenshots 45 and 46). The table compares the same 240 tests across the three runs of the second part of the task.

| Run | Passed | Failed | Skipped |
|---|---|---|---|
| Morning of 12 December, before Conditional Access and Microsoft 365 | 159 | 55 | 26 |
| Checkpoint after the device platform policy, 21:38 | 173 | 41 | 26 |
| Final, 01:02 | 177 | 37 | 26 |
| Final, corrected (see below) | 176 | 38 | 26 |

No test that passed in an earlier run failed in a later one.

| Feature | Morning | Checkpoint | Final |
|---|---|---|---|
| Conditional Access | 34 failed of 62 | 24 failed | 21 failed |
| Microsoft 365 organisation settings | 3 failed of 8 | 0 failed | 0 failed |
| Microsoft 365 teams and groups | 1 failed of 2 | 0 failed | 0 failed |
| Microsoft 365 administrative accounts | 1 failed of 3 | 1 failed | 1 failed (reported as 0, see below) |

**A green result that is not real.** The final run was made with the technical read-only account, not the daily administrator, for the reason given below. Under that account CIS.M365.1.1.4 passed, but the daily administrator still holds an active Global Administrator role and a full E5 licence, which the same test reported correctly in the checkpoint run. The account a scan runs under changes what some tests can see. The test is counted as failed, which puts the real pass rate at 82 % rather than the 83 % the report shows.

**Why the final run used the read-only account.** A full run under the daily administrator opened a Windows account picker for every single test. The sign-in log showed each of those sign-ins succeeding and every Conditional Access policy passing, so the tenant was issuing tokens; the client was not keeping them. The same run under `lab-claude-reader`, which holds Global Reader through PIM, ran without a prompt. Global Reader is what Maester recommends for scanning, so the final result is also a least-privilege scan. The cause of the prompts on the administrator account was not found and is listed under open items.

### What stays open in Conditional Access, and why

| Tests | Reason |
|---|---|
| CIS.M365.5.2.2.9, CIS.M365.5.2.2.10, CIS.M365.5.2.2.11, CISA.MS.AAD.3.7, CISA.MS.AAD.3.8, MT.1001, MT.1014, MT.1017, MT.1018 | Require compliant or managed devices, or Intune enrolment. Intune is out of scope for this tenant. |
| CIS.M365.5.2.2.16 | Token protection; not enforced in this task. |
| ASD.ISM-1872, CISA.MS.AAD.3.1 | Phishing-resistant MFA for all users. Administrators have it; for everyone else the policy remains in Report-only. |
| CISA.MS.AAD.3.6 | Administrators are held to a custom authentication strength limited to Authenticator passkeys; the test accepts only the built-in strength by name. |
| CIS.M365.5.2.2.6, CIS.M365.5.2.2.8, CISA.MS.AAD.2.1, MT.1013 | User risk is remediated rather than blocked, and medium sign-in risk gets MFA rather than a block, as described in this chapter. |
| MT.1011 | Security info registration requires MFA everywhere; the test looks for the template's trusted-location exclusion. |
| MT.1019 | Application enforced restrictions are scoped to browsers, as CIS requires; this test requires all client types. |
| MT.1036, MT.1071 | Exclusions without a fallback policy, and no policy naming Azure DevOps explicitly; accepted for this tenant. |

## Open items

- **Scanning as the daily administrator.** Why a full Maester run under `Pavel_Lab` prompts for an account on every test.
- **Global Administrator eligibility of `Pavel_Lab` ends on 19 February 2027** and has to be extended before then.
- **Emergency access account with Authenticator on a personal phone.** `lab-bg-admin-02` has Microsoft Authenticator registered. In a one-person lab the phone is necessarily personal; in an organisation the method belongs on a shared device or a key in a safe.
- **Access for an external reviewer.** To be designed separately, including how the administrative passkey requirement affects a guest with a reader role.

## Accepted risks

**Default inbound cross-tenant access stays open (CISA.MS.AAD.8.3).** The benchmark expects the default inbound cross-tenant access policy to block external users, groups and applications, with specific partner organisations allowed individually.

This was not done. Blocking the inbound default is a tenant-wide switch whose blast radius is every existing collaboration: Microsoft's own guidance warns that changing inbound or outbound defaults to Block access can block existing business-critical access to applications. It is also not a single control — blocking all external users and groups requires blocking access to all internal applications as well, and it can break cross-tenant synchronisation where that is configured. In an organisation of any size, the realistic outcome of flipping it without a per-partner allow list already in place is that collaboration stops working on Monday morning and the setting is reverted by lunchtime.

The risk the benchmark is aiming at is uncontrolled inbound collaboration. That risk is addressed here on two other layers: invitations are limited to holders of an administrative or Guest Inviter role, and they can only be sent to an explicit allow list of domains. An attacker cannot invite themselves in, and a well-meaning employee cannot invite an unapproved domain. What remains open is a default that only matters once an invitation has already been approved.

The correct production sequence, if this were to be closed, is to enumerate partner tenants first, create organisation-specific inbound settings for each, verify them, and only then change the default. That is a project, not a setting, and it is out of scope for this tenant, which exists to demonstrate B2B collaboration.

## Lessons learned

- **Read the live configuration before trusting a note.** Two of the fourteen policies were not what the notes said: the all-users MFA policy had its trusted location in *Include* and applied to nobody, and the device code block carried an exclusion that was never documented.
- **A passing test is not a working control.** MT.1015 ignores exclusions, CIS.M365.5.2.2.15 rewards a trusted-IP exclusion that adds nothing, CISA.MS.AAD.3.6 checks a display name, and CIS.M365.1.1.4 passed only because of the account the scan ran under.
- **A group in a policy is only as safe as whoever manages the group.** Groups that scope Conditional Access belong in role-assignable groups or restricted administrative units.
- **Report-only needs the sign-in log, and the log needs patience.** Policy changes take minutes to apply and sign-ins minutes to appear; reading either too early produced wrong conclusions more than once.
- **Know where your own tools sign in from.** The connector's token requests come from Anthropic's servers in the United States, which a country allow-list would have blocked; the exception was scoped to that one account and Anthropic's published ranges.
- **Excluding emergency access accounts from every policy also excludes them from every session limit.** A forgotten browser window was a Global Administrator for a whole day; only the drill found it.

## Evidence

```text
evidence/task-35-entra-id-remediation/
├── task-35-01-maester-before-redacted.png
├── task-35-02-device-settings-before-redacted.png
├── task-35-03-device-settings-after-redacted.png
├── task-35-04-external-collaboration-before-redacted.png
├── task-35-05-external-collaboration-after-redacted.png
├── task-35-06-password-protection-before-redacted.png
├── task-35-07-password-protection-after-redacted.png
├── task-35-08-authorization-policy-before-redacted.png
├── task-35-09-authorization-policy-after-redacted.png
├── task-35-10-authenticator-settings-before-redacted.png
├── task-35-11-authenticator-settings-after-redacted.png
├── task-35-12-tap-one-time-use-redacted.png
├── task-35-13-application-policies-before-redacted.png
├── task-35-14-application-policies-after-redacted.png
├── task-35-15-pim-ga-settings-redacted.png
├── task-35-16-pim-pra-settings-redacted.png
├── task-35-17-pim-activation-approval-redacted.png
├── task-35-18-pim-eligible-assignments-redacted.png
├── task-35-19-ca-policies-before-redacted.png
├── task-35-20-user-owned-apps-after-redacted.png
├── task-35-21-third-party-storage-after-redacted.png
├── task-35-22-idle-session-timeout-after-redacted.png
├── task-35-23-ca-o365-app-enforced-restrictions-redacted.png
├── task-35-24-m365-groups-private-redacted.png
├── task-35-25-ca-signin-risk-every-time-redacted.png
├── task-35-26-ca-admin-roles-expanded-redacted.png
├── task-35-27-ca-mfa-all-users-gap-before-redacted.png
├── task-35-28-ca-mfa-all-users-applied-after-redacted.png
├── task-35-29-ca-session-management-all-users-redacted.png
├── task-35-30-ca-admin-session-4h-redacted.png
├── task-35-31-ca-security-info-blocked-without-tap-redacted.png
├── task-35-32-ca-security-info-registration-allowed-redacted.png
├── task-35-33-tap-issued-used-method-registered-redacted.png
├── task-35-34-ca-unknown-platforms-report-only-redacted.png
├── task-35-35-ca-unknown-platforms-on-redacted.png
├── task-35-36-ca-terms-of-use-all-users-redacted.png
├── task-35-37-ca-terms-of-use-accepted-redacted.png
├── task-35-38-named-locations-after-redacted.png
├── task-35-39-ca-block-outside-allowed-countries-redacted.png
├── task-35-40-ca-block-claude-reader-outside-allowed-locations-redacted.png
├── task-35-41-ca-allow-list-report-only-cz-redacted.png
├── task-35-42-ca-reader-lock-report-only-us-redacted.png
├── task-35-43-ca-allow-list-on-redacted.png
├── task-35-44-breakglass-drill-signin-redacted.png
├── task-35-45-maester-final-summary-redacted.png
├── task-35-46-maester-final-entra-id-redacted.png
└── task-35-47-ca-signin-risk-high-block-redacted.png
```
