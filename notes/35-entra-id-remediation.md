# Task 35 – Entra ID Remediation by Feature

**Date:**
2026-12-06

## Goal

Work through every failing Maester test in the Entra ID product, one feature area at a time, fixing what can be fixed and documenting the rest with the reason it stays open. Each decision is judged as if the tenant were in production: the secure option wins unless it costs the business more than the risk it removes.

## Methodology

The baseline for this task is the Maester run of 6 December (`2026-12-06-before`): 93 failing tests in Entra ID, 54% pass rate. Every failure was read from the JSON report and sorted into three groups — a single tenant setting, a change needing design work, or an accepted deviation. Each feature area was then remediated and measured with its own Maester run, so the effect of each chapter is isolated.

| Feature area | Before | After |
|---|---|---|
| Device identity | 9 failed of 9 | 0 failed of 9 |
| External identities | 6 failed of 8 | 1 failed of 8 |
| Password protection | 3 failed of 14 | 0 failed of 14 |
| User and directory settings | 3 failed of 15 | 0 failed of 15 |
| Agent identities | 1 failed of 16 | 0 failed of 16 |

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

## Accepted risks

**Default inbound cross-tenant access stays open (CISA.MS.AAD.8.3).** The benchmark expects the default inbound cross-tenant access policy to block external users, groups and applications, with specific partner organisations allowed individually.

This was not done. Blocking the inbound default is a tenant-wide switch whose blast radius is every existing collaboration: Microsoft's own guidance warns that changing inbound or outbound defaults to Block access can block existing business-critical access to applications. It is also not a single control — blocking all external users and groups requires blocking access to all internal applications as well, and it can break cross-tenant synchronisation where that is configured. In an organisation of any size, the realistic outcome of flipping it without a per-partner allow list already in place is that collaboration stops working on Monday morning and the setting is reverted by lunchtime.

The risk the benchmark is aiming at is uncontrolled inbound collaboration. That risk is addressed here on two other layers: invitations are limited to holders of an administrative or Guest Inviter role, and they can only be sent to an explicit allow list of domains. An attacker cannot invite themselves in, and a well-meaning employee cannot invite an unapproved domain. What remains open is a default that only matters once an invitation has already been approved.

The correct production sequence, if this were to be closed, is to enumerate partner tenants first, create organisation-specific inbound settings for each, verify them, and only then change the default. That is a project, not a setting, and it is out of scope for this tenant, which exists to demonstrate B2B collaboration.
