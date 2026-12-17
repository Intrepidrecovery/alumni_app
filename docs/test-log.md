# Intrepid Connect: end-to-end test log (Task 9)

Date: 2026-12-16. Org: developer sandbox `sbx` (`kyle@apexwellness.com.alumniapp`,
Org Id `00DkI000000FccrUAC`). Production (`main`) was not touched.

## How this was tested, and what that means

The Intrepid Connect site is **not published** (Network status `UnderConstruction`), so no
browser or phone can reach it. The plan's Step 1 (open the link on a phone) and Step 2
(screenshots) could not be done as written. **There are no screenshots**: none were possible,
and none are faked here.

Instead, the journey was run at the Apex level, through the same `@AuraEnabled` methods the
LWCs call (`AlumniAppController.redeemLink`, `confirmIdentity`, `completeFirstRun`, `getHome`,
`submitCheckIn`), in two ways:

1. **Committed Apex test class `AlumniAppEndToEndTest`** (repeatable). Every alumnus-facing call
   runs inside `System.runAs` as the **real guest user of the site** (`Intrepid Connect Site Guest
User`, `005kI000000ZOWLQA4`, profile `Intrepid Connect Profile`, Guest User License). Staff
   steps (creating the invite) run as the test user. Test data is discarded by the platform.
2. **Anonymous Apex in `sbx`**, one run per alumnus, as the sandbox admin (not the guest). Each
   run ends with a deliberate exception, so **every write is rolled back**: no rows persist and
   nothing can be sent (no transaction commits). Script kept out of the repo; outputs below.

Safety: invites use the **Manual** channel (link returned to the caller, nothing sent).
`Sms_Enabled__c` stayed `false`. No real phone numbers or emails were used: synthetic alumni
are `ZZ Test Alumni 1..3`, fake DOBs, phones `555-010-010x`, emails `@example.invalid`. Apex
tests never deliver email. After the runs, `sbx` holds 0 `Alumni__c`, 0 `Alumni_Invite__c`,
0 `Alumni_App_Session__c`, 0 `Alumni_Check_In__c` (queried; see below).

The three synthetic alumni:

| #   | Set-up                                                                | Used for                                       |
| --- | --------------------------------------------------------------------- | ---------------------------------------------- |
| 1   | Coordinator = active user                                             | full journey, alert to coordinator             |
| 2   | No coordinator, owner = running user, staff sobriety date 45 days ago | Home falls back to staff date, alert to owner  |
| 3   | Coordinator and owner = a user then deactivated                       | lockout, re-invite, configured owner, unrouted |

## Results by scenario

Command (test class):

```
sf apex run test --target-org sbx --class-names AlumniAppEndToEndTest --result-format human --wait 20
```

Output (run `707kI000000xGxb`):

```
AlumniAppEndToEndTest.alumnus1_fullJourneyAsSiteGuest                               Pass  4877
AlumniAppEndToEndTest.alumnus2_staffSobrietyDateAndAlertToRecordOwner               Pass  1080
AlumniAppEndToEndTest.alumnus3_lockoutAfterFiveWrongThenReinviteAndConfiguredOwner  Pass  1924
AlumniAppEndToEndTest.alumnus3_nobodyToRouteTo_flagsUnroutedAndKeepsCheckIn         Pass   831
Outcome Passed   Tests Ran 5 (4 methods + @TestSetup)   Pass Rate 100%
```

Anonymous Apex outputs (rolled back; `USER_DEBUG` lines from the returned log):

```
E2E#1 redeem.ok=true needsIdentity=true needsFirstRun=true wrong1=false wrong2=false right=true
  firstRun=true home{ok=true daysSober=100 toNext=80 label=6 months checkedInToday=false}
  checkIn{ok=true showSupport=true} reuse{ok=false error=LINK_INVALID} secondCheckIn.ok=true
  checkInRows=1 alumni{lastCheckIn=2026-12-16 mood=Okay status=Active unrouted=false}
  task{ownerIsRecordOwner=true priority=High subject=Alumni app check-in needs follow-up}
  SOQL=37 DML=38 CPU=241
E2E-AUDIT INVITE_CREATED, LINK_REDEEMED, SESSION_STARTED, IDENTITY_FAILED, IDENTITY_FAILED,
  LOGIN, FIRST_RUN_COMPLETED, CHECK_IN, REDEEM_FAILED, CHECK_IN      (all prefixed ALUMNI_APP_)

E2E#2 (same as #1, no app sobriety date given and no staff date) home{daysSober=null ...}
  checkIn{ok=true showSupport=true} reuse{ok=false error=LINK_INVALID} checkInRows=1
  alumni{status=Active mood=Okay} task{ownerIsRecordOwner=true priority=High}  SOQL=37 DML=38

E2E#3 redeem.ok=true wrongx5=(false, false, false, false, false) rightAfterLock=false
  homeWhileLocked.ok=false
E2E-AUDIT INVITE_CREATED, LINK_REDEEMED, SESSION_STARTED, IDENTITY_FAILED x5,
  IDENTITY_LOCKED, IDENTITY_LOCKED, IDENTITY_REQUIRED
E2E pre-existing ZZ rows=0
FATAL_ERROR System.IllegalArgumentException: E2E_ROLLBACK_ON_PURPOSE: all writes discarded
```

| Scenario                                       | What was run                                | Actual result                                                                                                                                                                                                                                                                                                                                                                                          | Pass/fail                      |
| ---------------------------------------------- | ------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------ |
| (a) Invite, redeem, wrong DOB twice then right | Test #1 as site guest; anon #1, #2          | Invite `Pending`, only SHA-256 hash stored (asserted equal to `hash(link)`, not the link). `redeemLink` ok, `needsIdentity` and `needsFirstRun` true. `getHome` before DOB refused. Two wrong DOBs return `false`, right DOB `true`; invite `Redeemed`, `Failed_Attempts__c = 2`                                                                                                                       | PASS                           |
| (a) Lockout after 5 wrong                      | Test #3 as site guest; anon #3              | 5 wrong return `false`; the **correct** DOB is then refused; Home refused; `Failed_Attempts__c = 5`; `IDENTITY_LOCKED` audited at the 5th failure and on the next attempt. A fresh staff invite gives a new counter and the right DOB then succeeds                                                                                                                                                    | PASS                           |
| (b) First run                                  | Tests #1, #2, #3                            | `completeFirstRun` true; consent date set; `App_Sobriety_Date__c` = given date; staff `Sobriety_Date__c` untouched (null stays null); reminder `Email` (#1), blank -> `None` (#2)                                                                                                                                                                                                                      | PASS                           |
| (c) Home values                                | Tests #1, #2; anon #1                       | #1: first name, `daysSober = 100`, 80 days to `6 months`, coordinator name, `needsFirstRun = false`, `checkedInToday` false then true. #2 (no app date): falls back to staff date, `daysSober = 45`, 15 to `60-day`, coordinator null                                                                                                                                                                  | PASS                           |
| (d) Struggling + High: Task and alert routing  | Tests #1, #2, #3 (two methods); anon #1, #2 | One High-priority Task, subject `Alumni app check-in needs follow-up`, no description, due today. Routing: coordinator (#1), record owner when no coordinator (#2), configured `Alert_Owner_Id__c` when coordinator and owner inactive (#3), and with no configured owner: no Task, `App_Alert_Unrouted__c = true`, `ALERT_UNROUTED` audit, check-in still saved (#3). `showSupport` true (988 notice) | PASS                           |
| (d) Record roll-up                             | Tests #1, #3; anon #1, #2                   | `App_Last_Check_In__c` = today (Mountain), `Last_Check_In_Mood__c` = latest mood, `App_Status__c = Active`, `First_App_Login__c`/`Last_App_Login__c` set                                                                                                                                                                                                                                               | PASS                           |
| (e) Audit events                               | Tests #1, #3; anon #1-#3                    | Rows for invite, redeem, session start, each wrong DOB, lock, login (success), first run, each check-in, failed re-redeem, unrouted alert. No audit row contains the raw token or the DOB (asserted)                                                                                                                                                                                                   | PASS                           |
| (f) Re-using the link                          | Test #1; anon #1, #2                        | `ok=false`, `error=LINK_INVALID`, no session; serialised result identical to an unknown token's; `REDEEM_FAILED` audited                                                                                                                                                                                                                                                                               | PASS                           |
| (g) Same-day second check-in                   | Test #1; anon #1, #2                        | Still one `Alumni_Check_In__c` (mood/cravings updated to Okay/Mild), still one Task (deduped), second `CHECK_IN` audit                                                                                                                                                                                                                                                                                 | PASS                           |
| (h) Status refresh gives Active                | Tests #1, #2                                | `Alumni_App_Status_Compute` subflow with the record's fresh login/check-in returns `Active`                                                                                                                                                                                                                                                                                                            | PASS (subflow only; see below) |

## Live read-only checks in sbx

```
sf data query --target-org sbx --query "SELECT ApiName, IsActive, ActiveVersionId, ProcessType, TriggerType FROM FlowDefinitionView WHERE ApiName IN (...)"
Alumni_App_Status_Compute  true  301kI000000bBz1QAE  AutoLaunchedFlow  null
Alumni_App_Status_Refresh  true  301kI000000bBz0QAE  AutoLaunchedFlow  Scheduled
Send_Alumni_App_Link       true  301kI000000b4jGQAQ  Flow              null

SELECT CronJobDetail.Name, CronJobDetail.JobType, State, NextFireTime, PreviousFireTime, CronExpression FROM CronTrigger
Alumni_App_Status_Refresh-2  6  WAITING  2026-12-17T11:00:00Z  null  0 0 6 ? * * *
```

- Scheduled flow `Alumni_App_Status_Refresh` is **Active** and has a **scheduled job, WAITING,
  next run 2026-12-17 11:00 UTC**. It has **never run yet** (`PreviousFireTime` null), so a real
  run of the scheduled flow is still unobserved. Note: the org time zone is `America/New_York`,
  so the job fires at 06:00 Eastern = **04:00 Mountain**, not 06:00 Mountain.
- Site: `Intrepid_Connect1` (LWR, prefix `connect`) and `Intrepid_Connect` (VF companion), both
  `Active` as Site records; Network `Intrepid Connect` is `UnderConstruction` (not published).
- Guest user `005kI000000ZOWLQA4`: `UserType = Guest`, active, profile `Intrepid Connect Profile`,
  licence `Guest User License`. Permission set assignments (`SELECT PermissionSetId,
PermissionSet.Name, PermissionSet.IsOwnedByProfile, PermissionSet.Profile.Name FROM
PermissionSetAssignment WHERE AssigneeId = '005kI000000ZOWLQA4'`): exactly 1 row,
  `0PSkI0000002CJdWAM` / `X00ekI0000009N73QAE`, `IsOwnedByProfile = true`, profile
  `Intrepid Connect Profile`, i.e. only the profile's own permission set. Permission set licence
  assignments: 0.
- Guest setup access: ApexClass `01pkI0000002TcDQAU` (= `AlumniAppController`, the only class),
  one TabSet, five VF error pages. Object permissions: 0 rows. Field permissions granting read
  or edit: 0. System perms: `ApiEnabled=false`, `RunFlow=false`, `ViewAllData=false`,
  `ActivitiesAccess=true`.
- Licences: Guest User License 9 used / 25; Salesforce 29 / 30.
- `Alumni_App_Setting__mdt.Default` in sbx: `Alert_Owner_Id__c` **blank**, `Sms_Enabled__c`
  false, `Site_Base_Url__c` set to the sandbox site URL.
- Clean-up check after all runs: `Alumni__c` 0 (including `ZZ Test%` 0), `Alumni_Invite__c` 0,
  `Alumni_App_Session__c` 0, `Alumni_Check_In__c` 0.

## Full suites

- Apex, all app test classes on sbx (run `707kI000000xUnh`; after fix round 1, run
  `707kI000000xVgY`): **109 methods passed, 0 failed** (CLI "Tests Ran 110" counts the
  `@TestSetup` row): the earlier 105 plus 4 new.
- The E2E class also asserts that no audit row (Name, type, summary, metadata, actor) contains any
  raw link, session token, the DOB or any wrong DOB tried (ISO and `Date.format()` forms,
  including alumnus 3's five lockout attempts); that no Messaging email call was made
  (`Limits.getEmailInvocations() = 0`); and that no `AlumniCtmSmsJob` was queued.
  `Sms_Enabled__c` is false in sbx.
- Jest: **7 suites, 40 tests passed**.

## Findings

1. One whole journey costs about **37 SOQL / 38 DML** when run in a single transaction (anon
   run). Running all three alumni in one anonymous transaction hit `Too many SOQL queries: 101`.
   Not a defect for the real site (each LWC call is its own transaction, using a fraction of
   that), but org automation on `Alumni__c` adds to every call's cost.
2. `Alert_Owner_Id__c` is blank in sbx. With it blank, an alumnus whose coordinator and owner
   are inactive gets **no Task**, only the `App_Alert_Unrouted__c` flag. Set it to the on-call
   user or queue before launch (pre-launch TODO already recorded).
3. Status refresh runs at 04:00 Mountain (org time zone is Eastern). Harmless for a daily
   status, but not what "06:00" in the metadata suggests.
4. The scheduled flow itself has not fired yet; only its subflow is tested.
5. **Pre-launch decision: staff cannot read the audit trail.** Audit rows are written (verified
   above), but nothing in this repo grants access to `App_Audit_Event__c`: no permission set,
   profile, layout or tab references it, and `Alumni_App_Staff` has no object or field access
   to it. In sbx (read-only queries on `ObjectPermissions` / `FieldPermissions` for
   `App_Audit_Event__c`): object Read exists only on the System Administrator, `BD Rep(kyle)`
   and `DirectorBusiness` profiles and the `sfdc_slack` permission set; field read on its custom
   fields exists only in `sfdc_slack`. Even the sbx System Administrator got
   `No such column 'Event_Type__c'` when querying without system mode. Today the trail is
   readable only in system mode (Apex) or by a user given explicit field access. Rows carry
   alumni record Ids in `Metadata_JSON__c`, so who may read them is the owner's call. Options:
   grant read on `App_Audit_Event__c` and its fields through `Alumni_App_Staff`, or through a
   separate admin-only permission set. Not changed in this task.
6. The sandbox's **email deliverability setting was not checked** in this task. No email could
   be sent by these runs either way (Apex tests never deliver; anonymous runs rolled back).

## NOT VERIFIED (needs a published site, a real device or real delivery)

- Real browser and phone rendering of `/start`, `/verify`, `/welcome`, `/home`, `/check-in`;
  layout at 320 px, touch targets, focus order, screen reader announcements.
- **Poppins font** actually loading under native shadow DOM on LWR.
- **Route reachability**: that `/start /verify /welcome /home /check-in` resolve under
  `/connect`, and that the built-in **login / register / forgot-password routes** are not usable
  by the guest.
- The **300-request burst** (rate limiting / guest concurrency) against the live site.
- **Email and SMS delivery** of the link (Email channel via Messaging; SMS via CTM is disabled),
  including the neutral wording as received.
- The **Task assignment email** from guest context (`triggerUserEmail = true`) actually
  reaching the coordinator. Apex tests do not send email, and the anonymous runs rolled back.
- Whether **`ActivitiesAccess`** on the guest profile is needed (controller DML is system mode;
  removing it needs a live guest check-in to prove).
- **`allowStandardPortalPages`** on the VF companion site: setting it false and confirming
  nothing breaks needs the live site.
- That the LWCs call these Apex methods with the same arguments the tests use (covered only by
  Jest with mocked Apex).
- **Screenshots**: none exist; none could be taken.
- **Site index page `FileNotFound`** (changed from `CommunitiesLanding` so the manifest
  `GuestAccessTest` passes): check once after publishing that the site root still behaves as
  expected (the app pages are reached by their own routes).
- **Call back Task email content**: that the assignment email for a call back Task shows only the
  neutral Comments and not the App Call Back Note field (custom fields are not part of the
  standard notification, but this was not seen in a real inbox).

## Final review fix wave (2026-12-16)

Changed: staff "Revoke app access" action (flow `Revoke_Alumni_App_Access`, class
`AlumniRevokeAccessInvocable`, quick action on the Alumni Layout); `App_Status__c = Revoked` is
now refused by session validation, the date-of-birth check, link redeem and Send App Link, and no
Apex overwrites it. New error code `SESSION_INVALID` (session failed validation, any cause, one
identical result) vs `UNAVAILABLE` (temporary): `confirmIdentity`, `completeFirstRun` and
`updateSobrietyDate` now return `{ ok, error }` instead of a Boolean (same six guest methods).
Home keeps the session and offers a retry on `UNAVAILABLE`; check-in, first-run, verify and Home
show the expired-link message on `SESSION_INVALID`; `/welcome` sends an unverified session to
`/verify`. Same-day check-in resubmits keep the more severe mood and cravings, append the new
note (`\nUpdate h:mm AM/PM MT: ...`, 2,000 characters in all) and keep a follow-up request;
`Last_Check_In_Mood__c` follows the kept mood. An unexpected error during a concerning check-in
still sets `App_Alert_Unrouted__c` after the rollback, and `CONTROLLER_ERROR` audits now carry the
token-resolved alumni Id. Staff: check-ins read-only, invite Status/Expires/Failed Attempts
read-only; Alumni Check-Ins related list on the layout; new report `Alumni app check-ins`;
adoption report filters to Invited/Active/Lapsing/Inactive/Revoked (no blanks); dashboard is
dynamic (logged-in user). `manifest/package-app.xml` and README "Deploying to production" added.

Verified in `sbx` (production not touched):

- `npx sfdx-lwc-jest`: 7 suites, 47 tests passed (12 of them fail against the previous LWC code).
- `npx eslint force-app/main/default/lwc`: clean.
- Dry-run then deploy of the changed components: deploy `0AfkI0000005cKoSAI` Succeeded; after
  the pre-commit formatting, dry-run `0AfkI0000005cz7SAA` then deploy `0AfkI0000005VxeSAE`
  Succeeded (the committed source is what is in `sbx`).
- All app Apex tests (`AlumniAppControllerTest`, `AlumniAppEndToEndTest`,
  `AlumniAppStatusRefreshTest`, `AlumniAuditServiceTest`, `AlumniInviteInvocableTest`,
  `AlumniSessionServiceTest`, `AlumniTokenServiceTest`, `AlumniRevokeAccessInvocableTest`,
  `GuestAccessTest`): run `707kI000000xFE3`, 127 ran, 127 passed; re-run on the formatted
  source `707kI000000xW7n`, 127 ran, 127 passed. Guest still has class access
  to `AlumniAppController` only.
- Manifest dry-run against `sbx` (`--manifest manifest/package-app.xml --dry-run`): deploy
  `0AfkI0000005byESAQ`, checkOnly, 123/123 components, 0 errors.

Not verified: the Revoke app access action and the new related list/report/dashboard were not
clicked through in the UI; folder sharing to the staff group is a manual post-deploy step.

Tooling: `.prettierrc` now turns off embedded-language formatting for XML. Without it the
pre-commit prettier run rewrote `<flow>Name</flow>` in the permission set to `<flow>Name;</flow>`
(treated as embedded code), which broke the deploy.

## Recovery, Events, Resources and Support pages (2026-12-17)

New guest methods `getRecovery`, `getEvents`, `getResources`, `getSupport` and `requestCallback`
(token only, validated session, system-mode queries scoped to the token-resolved alumnus, neutral
`UNAVAILABLE` / `SESSION_INVALID` results, rollback and `CONTROLLER_ERROR` audit on failure). New
objects `Alumni_Event__c` and `Alumni_Resource__c` (staff-maintained, guest has no object access).
Site index page changed from `CommunitiesLanding` to `FileNotFound`, which fixes the manifest
`GuestAccessTest` failure.

Verified in `sbx` (production not touched, site not published):

- `npx sfdx-lwc-jest`: 13 suites, 122 tests passed. `npx eslint force-app/main/default/lwc`: clean.
- All app Apex tests (11 classes, adds `AlumniAppPagesTest` and `AlumniCtmSmsSenderTest`): run
  `707kI000000z0ak`, 161 methods, all passed; `AlumniAppController` 97%, `AlumniCtmSmsSender` 100%.
- Manifest check-only (`--manifest manifest/package-app.xml --dry-run --test-level
RunSpecifiedTests`, 11 classes): deploy `0AfkI0000005ttVSAQ`, 226/226 components, 161/161 tests.
- `AlumniAppPagesTest` runs every new method as the real site guest user: unknown, blank, null,
  revoked and unverified tokens all get the same `SESSION_INVALID`; forced faults give a neutral
  `UNAVAILABLE`, roll back, and write a `CONTROLLER_ERROR` audit. `GuestAccessTest` checks the
  guest cannot query the new objects and that `AlumniAppController` exposes exactly the eleven
  guest methods.
- Layout check in a local Playwright harness (real rendered component DOM, real CSS, Poppins from
  the static resource) at 320, 360, 390 and 1024 px for every page and state: no horizontal
  overflow, no tap target under 44 px, last content above the bottom tab bar, event filter chips
  scroll inside their row, Home floating button clears the tab bar. Found and fixed: the crisis
  panel read "call911" (missing space).
- Six generic public resources were added to `sbx` with `scripts/apex/seedAlumniResources.apex`
  and left there on purpose.

Not verified: the pages on the real (unpublished) site in a browser, Poppins on the real LWR site,
iOS safe-area spacing, a screen reader, and the Task assignment email for a call back request.
