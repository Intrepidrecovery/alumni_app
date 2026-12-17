# Intrepid Connect: Personal-link sign-in, Home, Daily check-in: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An alumnus taps a texted personal link, confirms identity, lands on a branded Home screen, and submits a daily check-in that staff see on the `Alumni__c` record in Salesforce.

**Architecture:** An Experience Cloud LWR site (guest user) hosts LWCs. LWCs call `@AuraEnabled` Apex that runs `without sharing`, validates a hashed invite token or session token on every call, and reads/writes only the one `Alumni__c` the token belongs to. The guest profile gets access to the Apex classes only, never to objects. Staff create invites from the alumni record; check-ins roll up to `Alumni__c`.

**Tech Stack:** Salesforce DX (source format, API 68.0), Apex + Apex tests, LWC on LWR Experience Cloud, Flow, `sf` CLI. Styling from the Intrepid Recovery design system tokens (CSS custom properties).

**Spec:** `/home/user/docs/superpowers/specs/2026-12-16-intrepid-connect-alumni-app-design.md`

## Global Constraints

- Org is **Enterprise Edition, production** ("Apex Wellness Group", `kyle@apexwellness.com`); no sandbox is attached. **No deploy to production until the user names the target org and approves** (Task 0).
- No per-alumnus licences; guest user only (25 Guest licences, 8 used).
- Link: 256-bit random token, **only the hash stored**, expires **72 h**, **single use**. Session: **30-day sliding**, hash stored, revocable.
- Identity check before any data: confirm **date of birth** (`Patient_DOB__c`) with its own rate limit and lockout.
- SMS/email text is neutral: `Your Intrepid Connect link: {url}`. No treatment or recovery wording anywhere outside the signed-in app.
- Respect `SMS_Opt_Out__c` and `Preferred_Contact_Method__c`. Links go only to the phone/email already on the record.
- Write new fields (`App_*`); update `Last_Checkin_Date__c` only after the builder confirms nothing else writes it (see Task 2 step 1).
- Every login, redeem, failure and check-in writes an `App_Audit_Event__c`.
- Show 988 and the "not monitored 24/7" notice on check-in confirmation when mood is Struggling/Need support or cravings are High.
- Brand tokens: navy `#194a6d`, navy-dark `#123a57`, navy-deep `#0f2e45`, navy-tint `#eef3f7`, gold `#cd945a` (fill/rule only), gold-dark `#8f5c28` (text on light), ink `#1c2a36`, ink-muted `#4f5f6d`, border-strong `#7a8b99`, Poppins, radius 8/4/16, 44px min touch targets, sentence case.

## Review Focus

1. Expired, reused, malformed or empty token: a generic "link expired, ask for a new one" message, never revealing whether an alumni record exists.
2. Two `Alumni__c` records share one phone or email: invite creation refuses and flags for staff, never sends one link to the wrong person.
3. Alumnus has no `Patient_DOB__c`: sign-in cannot complete by itself; staff see "needs manual verification" rather than a blank pass.
4. Same-day duplicate check-in (double tap, two devices): one record per alumnus per Mountain-time day; second submit updates it.
5. Guest user tries to query `Alumni__c`, `Alumni_Check_In__c` or another alumnus's id directly: denied.
6. Struggling check-in with no coordinator on the record: alert still routes to the alumni on-call queue.
7. Very long or markup-containing note text: truncated at 2,000 characters, stored and rendered as plain text.

---

### Task 0: Project scaffold and target org

**Files:** Create: `/home/user/intrepid-connect/` (SFDX project: `sfdx-project.json`, `force-app/main/default/`, `.forceignore`, `.gitignore`, `README.md`)

**Interfaces:** Produces: an `sf`-deployable source tree; the alias of the **approved target org**.

- [ ] **Step 1:** `sf project generate --name intrepid-connect --template standard` in `/home/user`; `git init`; first commit.
- [ ] **Step 2:** Ask the user which org to deploy to. Preferred: create a **full/partial-copy or developer sandbox** from production and authorise it as alias `sbx`. Do not run any `sf project deploy` until this is answered. If the user explicitly chooses production, deploy only additive metadata and keep the site unpublished until Task 8 passes.
- [ ] **Step 3:** Pull existing metadata for `Alumni__c`, `App_Audit_Event__c`, the "Intrepid Alumni Hub" site (`ExperienceBundle`, `Network`, `CustomSite`) with `sf project retrieve start`. Inspect what the site already contains. Verify: files exist under `force-app/`; commit.

### Task 1: Data model

**Files:** Create: `force-app/main/default/objects/Alumni_Invite__c/`, `Alumni_App_Session__c/`, `Alumni_Check_In__c/` (object + field XML); Modify: `objects/Alumni__c/fields/App_Status__c`, `Last_App_Login__c`, `First_App_Login__c`, `App_Consent_Date__c`, `App_Last_Check_In__c`, `Last_Check_In_Mood__c`; Create permission set `Alumni_App_Staff`.

**Interfaces:** Produces (API names used by later tasks):

- `Alumni_Invite__c`: `Alumni__c` (lookup), `Token_Hash__c` (text 64, unique, external id), `Expires_At__c` (datetime), `Redeemed_At__c` (datetime), `Channel__c` (SMS/Email/Manual), `Status__c` (Pending/Redeemed/Expired/Revoked), `Failed_Attempts__c` (number).
- `Alumni_App_Session__c`: `Alumni__c`, `Token_Hash__c`, `Expires_At__c`, `Last_Seen__c`, `Revoked__c` (checkbox), `Identity_Verified__c` (checkbox).
- `Alumni_Check_In__c`: `Alumni__c` (master-detail), `Check_In_Date__c` (date), `Mood__c` (picklist Great/Good/Okay/Struggling/Need support), `Cravings__c` (None/Mild/Moderate/High), `Note__c` (long text 2000), `Wants_Follow_Up__c`, unique key `Alumni_Day_Key__c` (text, unique) = `{alumniId}-{yyyyMMdd}`.
- `Alumni__c.App_Status__c` picklist: Not invited / Invited / Active / Lapsing / Inactive / Revoked.

- [ ] **Step 1:** Write the metadata XML. Step 2: `sf project deploy validate` (check-only) against the approved org; expected: Succeeded. Step 3: Commit.

### Task 2: Token and session services (Apex)

**Files:** Create: `classes/AlumniTokenService.cls`, `AlumniSessionService.cls`, `AlumniAuditService.cls`, and `*Test.cls` for each.

**Interfaces:**

- Consumes: Task 1 objects.
- Produces:
  - `AlumniTokenService.createInvite(Id alumniId, String channel) -> String` returns the **raw token once**; stores SHA-256 hash; throws `AlumniAppException` if opted out, no contact method, or phone/email duplicated on another alumnus.
  - `AlumniTokenService.redeem(String rawToken) -> Id` returns alumni id, marks invite Redeemed; throws `AlumniAppException('LINK_INVALID')` for unknown, expired, used or revoked.
  - `AlumniSessionService.start(Id alumniId) -> String` raw session token; `validate(String rawToken) -> Id` alumni id and slides expiry; `revoke(Id alumniId)`; `verifyIdentity(String sessionToken, Date dob) -> Boolean` (5 attempts then lock, audited).
  - `AlumniAuditService.log(Id alumniId, String action, String detail)` writes `App_Audit_Event__c`.

- [ ] **Step 1:** Audit what currently writes `Last_Checkin_Date__c` and `Sobriety_Date__c` (search retrieved Flows, triggers, CTM sync classes). Record the answer in `README.md`; if something else writes them, keep app fields separate.
- [ ] **Step 2: Write failing tests:** `createInvite_storesHashNotRawToken`, `redeem_succeedsOnce_thenFailsWithLinkInvalid`, `redeem_failsAfter72Hours`, `createInvite_refusesOptedOutAlumnus`, `createInvite_refusesSharedPhone`, `validate_slidesExpiryBy30Days`, `verifyIdentity_locksAfterFiveWrongDates`, `verifyIdentity_failsWhenDobMissing`. Run `sf apex run test --tests AlumniTokenServiceTest AlumniSessionServiceTest --result-format human`; expected FAIL (classes missing).
- [ ] **Step 3:** Implement the classes; hash with `Crypto.generateDigest('SHA-256', ...)`, raw token from `Crypto.generateAesKey(256)` encoded URL-safe. Step 4: tests PASS. Step 5: commit.

### Task 3: Guest-facing controller

**Files:** Create: `classes/AlumniAppController.cls`, `AlumniAppControllerTest.cls`.

**Interfaces:** Consumes Task 2. Produces `@AuraEnabled` methods, all `without sharing`, all taking a session token and resolving the alumnus server-side (never accepting an alumni id from the client):

- `redeemLink(String token) -> SessionResult {String sessionToken; Boolean needsIdentity; Boolean needsFirstRun}`
- `confirmIdentity(String sessionToken, Date dob) -> Boolean`
- `completeFirstRun(String sessionToken, Date sobrietyDate, Boolean consent, String reminderPref)`
- `getHome(String sessionToken) -> HomeData {String firstName; Integer daysSober; Integer daysToNextMilestone; String nextMilestoneLabel; Boolean checkedInToday; String coordinatorName}`
- `submitCheckIn(String sessionToken, String mood, String cravings, String note, Boolean wantsFollowUp) -> CheckInResult {Boolean showSupport}`

- [ ] **Step 1: Failing tests:** `getHome_returnsOnlyOwnData`, `getHome_rejectsUnknownOrRevokedSession`, `getHome_rejectsSessionWithoutIdentityVerified`, `submitCheckIn_createsOneRecordPerMountainDay`, `submitCheckIn_truncatesNoteAt2000Characters`, `submitCheckIn_strugglingCreatesHighPriorityTaskForCoordinator`, `submitCheckIn_strugglingWithNoCoordinatorRoutesToOnCallQueue`, `submitCheckIn_updatesAlumniAppFieldsAndStatusActive`. Run the tests; expected FAIL.
- [ ] **Step 2:** Implement. Daily key uses `Alumni_Day_Key__c`; time zone America/Denver. Struggling/Need support/High cravings create a Task (High priority) and set `showSupport = true`. Step 3: tests PASS. Step 4: commit.

### Task 4: Invite creation for staff

**Files:** Create: `classes/AlumniInviteInvocable.cls` (+ test), Flow/quick action `Send_Alumni_App_Link`; Modify: `Alumni__c` page layout (button, App Status, Last App Login, Last App Check-In).

**Interfaces:** Consumes `AlumniTokenService.createInvite`. Produces `@InvocableMethod sendInvite(List<Id> alumniIds)` building `https://{site-domain}/s/start#t={token}` (token in the URL fragment so it is not sent to servers or logs) and sending: email via `Messaging.SingleEmailMessage` now; SMS via CTM only after the CTM check in Step 1.

- [ ] **Step 1:** Verify CTM can send outbound SMS programmatically (inspect `CTMIntegrationConfig__mdt`, `CTM_Text__c`, existing send classes; one test send to a staff phone with approval). If not, keep email plus a coordinator "copy link" button and flag a second SMS provider.
- [ ] **Step 2:** Test `sendInvite_createsPendingInviteAndSetsStatusInvited`; implement; run; commit.

### Task 5: Brand tokens and site shell

**Files:** Create: `lwc/alumniTheme/` (CSS custom properties from the Global Constraints tokens, Poppins `@font-face` as static resources), `lwc/alumniShell/` (header, bottom tab bar Home/Recovery/Check-in/Events/Resources/Support; only Home and Check-in enabled in this release); Modify: the reused LWR site's theme layout and branding.

**Interfaces:** Produces `c-alumni-shell` (slot for page content, `active` property) and CSS variables `--ir-navy`, `--ir-gold`, `--ir-ink` etc. consumed by Tasks 6-7.

- [ ] **Step 1:** Jest tests (`sfdx-lwc-jest`): `alumniShell renders six tabs with the active one marked`, `disabled tabs are not focusable`. Run `npx sfdx-lwc-jest`; expected FAIL, then implement, PASS.
- [ ] **Step 2:** Upload Poppins files from the design system as a static resource. Commit.

### Task 6: Sign-in, first-run, Home, check-in screens (LWC)

**Files:** Create: `lwc/alumniStart/` (reads `#t=` fragment, calls `redeemLink`, stores session token in memory + `sessionStorage` until the cookie approach is confirmed), `lwc/alumniIdentity/`, `lwc/alumniFirstRun/` (consent, sobriety date, reminder), `lwc/alumniHome/`, `lwc/alumniCheckIn/`, plus Jest tests.

**Interfaces:** Consumes Task 3 methods and Task 5 shell. Layouts follow the approved screens (Home: days ring, check-in card, quick access; check-in: mood, cravings, note, follow-up checkbox, submit, support panel when `showSupport`).

- [ ] **Step 1: Failing Jest tests:** `alumniStart shows link expired message when redeemLink rejects LINK_INVALID`, `alumniIdentity disables submit until a full date is entered`, `alumniHome shows 87 days and 3 days to 90-day milestone from mocked getHome`, `alumniCheckIn requires mood and cravings before enabling submit`, `alumniCheckIn shows 988 and not-monitored notice when showSupport is true`. Run; expected FAIL.
- [ ] **Step 2:** Implement the components; semantic buttons/labels, visible focus, 44px targets, WCAG AA contrast with the tokens. Step 3: tests PASS. Step 4: commit.

### Task 7: Guest security and publishing

**Files:** Modify: guest user profile (`profiles/Alumni Hub Profile`), site settings; Create: `classes/GuestAccessTest.cls`.

- [ ] **Step 1: Failing tests:** `guestUser_cannotQueryAlumniObject`, `guestUser_cannotQueryCheckInsOrInvites`, `guestUser_canCallOnlyAlumniAppController`. Run as the guest user (`System.runAs`); expected FAIL until the profile is trimmed.
- [ ] **Step 2:** Grant the guest profile Apex class access to `AlumniAppController` only; remove object/field access. Confirm the guest licence count (25, 8 used) and rate limits with a 300-request burst on the sandbox. Step 3: tests PASS; commit.
- [ ] **Step 4:** Publish the site on the approved org with **no public links**; invites only for named test alumni.

### Task 8: Staff visibility

**Files:** Create: list views (Struggling, Lapsing, Invited not opened), report + dashboard "Alumni app adoption", scheduled Flow `Alumni_App_Status_Refresh` (Active ≤7 days, Lapsing 8-21, Inactive 22+).

- [ ] **Step 1:** Flow test (Apex test invoking the flow with seeded alumni at 3, 10 and 30 days). Expected: Active, Lapsing, Inactive. Step 2: build; run; commit.

### Task 9: End-to-end on test alumni

- [ ] **Step 1:** Create 3 test `Alumni__c` records (staff phones, known DOBs). Send invites, open on a phone, wrong DOB twice then right, first-run, Home shows correct days, submit "Struggling / High": confirm Task + alert, `App_Last_Check_In__c` and status updated, audit events present, re-using the link fails.
- [ ] **Step 2:** Capture screenshots; write `docs/test-log.md`. Commit.

---

**Out of scope for this plan:** Recovery, Events, Resources, Support tabs (disabled placeholders), push notifications, reminders, messaging.
