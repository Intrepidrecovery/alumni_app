# Intrepid Connect (alumni app)

Salesforce DX project for the Intrepid Connect alumni app. Design: docs in /home/user/docs/superpowers.
Target org: developer sandbox alias `sbx` (never deploy to production without explicit approval).

## Setup

```
npm ci          # .npmrc sets legacy-peer-deps=true (the Salesforce lint plugins pin older eslint peers)
npx sfdx-lwc-jest
npx eslint force-app/main/default/lwc
```

## Field-ownership audit (Task 2, step 1, 2026-12-16)

Searched every Apex class, trigger and Flow retrieved from the `sbx` metadata copy of production
(682 class files, 46 trigger files, 389 flows) for `Last_Checkin_Date__c` and `Sobriety_Date__c`.

- `Alumni__c.Last_Checkin_Date__c` **is written by existing staff code**:
  `AlumniCoordinatorController.logContact` sets it to `Date.today()` whenever a coordinator logs a
  contact. It is also read by `AlumniTrackerController` (14-day overdue filter) and
  `AlumniCoordinatorController` ("checked in today"). The app therefore **does not write it**; app
  check-ins go to `App_Last_Check_In__c` (and `Last_Check_In_Mood__c`).
- `Alumni__c.Sobriety_Date__c`: no Apex, trigger or active Flow writes it. Only reads
  (`AlumniTrackerController`, `AlumniCoordinatorController`, `AlumniConsoleController`).
  `AlumniConsoleService` writes a `Sobriety_Date__c` on `Alumni_Follow_Up_Record__c` (different
  object), and the Obsolete flows `New_Sobriety_Episode` / `create_sobriety_episode` write
  `Sobriety_Log__c.Sobriety_Date__c`. It is maintained by hand (or by data loads not visible in
  metadata), so the app treats it as staff-owned and read-only.

## Apex access mode

At API 68 in this org, plain Apex DML enforces field-level security regardless of `with`/`without
sharing`. The guest user has no FLS on the app objects, so the alumni services use explicit
`WITH SYSTEM_MODE` / `AccessLevel.SYSTEM_MODE`, scoped to the token-resolved record.

## Dependencies

The project requires the existing org class `CTMService` (present in sandbox and production, not in this repo). `AlumniCtmSmsJob` and `AlumniCtmSmsSender` call `CTMService.sendSms`, so the SMS code will not compile in an org (scratch org, CI validation) that lacks `CTMService`. It is deliberately not stubbed here. SMS stays disabled unless `Alumni_App_Setting__mdt.Default.Sms_Enabled__c` is checked.

## Guest profile / production deploy prerequisites

The site guest user's profile is `Intrepid Connect Profile` (the guest of Site `Intrepid_Connect1`, path `/connect`). It may run `AlumniAppController` only, which exposes exactly eleven @AuraEnabled methods (`redeemLink`, `confirmIdentity`, `completeFirstRun`, `updateSobrietyDate`, `getHome`, `submitCheckIn`, `getRecovery`, `getEvents`, `getResources`, `getSupport`, `requestCallback`; `GuestAccessTest.alumniAppController_exposesExactlyTheElevenGuestMethods` reads the class source and fails if that list changes). Every one takes only the session token (never an alumni Id). The guest has no object or field access (events, resources and check-ins are read only through the controller, in system mode), and the only Visualforce pages it can open are the five error pages. `GuestAccessTest` enforces all of this. Before deploying to any org, especially production:

1. **The site must exist first.** `GuestAccessTest` and `AlumniAppControllerTest.submitCheckIn_worksAsAlumniSiteGuestUser` look up the guest through `Site.Name = 'Intrepid_Connect1'`, and they expect the profile name `Intrepid Connect Profile`. In an org without that site (scratch org, CI validation) these tests fail by design. Create the Experience Cloud site before deploying with tests.
2. **Always dry-run against production before a real deploy, and only with the owner's approval.** For example: `sf project deploy start --target-org <prod-alias> --manifest manifest/package-app.xml --dry-run --test-level RunSpecifiedTests --tests GuestAccessTest ...` (`<prod-alias>` is whatever alias the owner uses for production; nothing in this repo assumes one). The profile file lists about 1,069 fields as `readable=false, editable=false`, and that list was taken from the sandbox. A deploy fails if any of those fields does not exist in the target org, so remove only the entries the dry run reports missing in the target org before the real deploy. The real deploy also needs the owner's approval.
3. **Clean up leftover field permissions by hand.** The Metadata API cannot remove every guest field permission. In the sandbox, 5 rows survived the profile deploy and were deleted through the API: `ApprovalWorkItem.AssignedTo`, `Case.Source`, `ContactPointConsent.ContactPointTypeConsent`, `Event.LocationId` and `LiveChatTranscript.LocationId`. After deploying the profile, find any leftovers with:

   ```
   sf data query --target-org <org> -q "SELECT Id, SobjectType, Field, PermissionsRead, PermissionsEdit FROM FieldPermissions WHERE Parent.Profile.Name = 'Intrepid Connect Profile' AND (PermissionsRead = true OR PermissionsEdit = true)"
   ```

   Then delete each row with `sf data delete record --target-org <org> --sobject FieldPermissions --record-id <Id>`. `GuestAccessTest.guestProfile_hasNoObjectOrFieldPermissions` fails until no rows are left.

4. **New fields are not covered automatically.** The explicit-false list only covers fields that existed when it was generated. A custom field created later can default to guest-visible. `GuestAccessTest` is the guard: run it after adding fields, and add an explicit-false entry, or remove the access, for any field it reports.
5. **Set `Site_Base_Url__c` in each org.** `Alumni_App_Setting__mdt.Default.Site_Base_Url__c` is blank in the repo on purpose, so that a sandbox URL never reaches production. Set it in each org to that org's site URL, which you can find from `SELECT Domain.Domain, PathPrefix FROM DomainSite WHERE Site.Name = 'Intrepid_Connect1'` (the sandbox value is `https://apxwellnessgrp--alumniapp.sandbox.my.site.com/connect`). Invites are refused while the field is blank. Redeploying `customMetadata` from the repo blanks it again.
6. **The companion Visualforce site's index page is `FileNotFound`.** The `Intrepid_Connect` CustomSite used `CommunitiesLanding` as its index page; deploying the site with that value gives the guest profile access to `CommunitiesLanding` (whatever the profile file says), which failed `GuestAccessTest.guestProfile_hasNoLoginOrRegistrationPages` in a manifest check-only with tests. The index page is now the `FileNotFound` error page, which the guest may already open. Do not change it back in Setup.
7. **Login, registration and password routes stay.** LWR will not delete the login, self-register, forgot-password or check-password routes, or make them private. Their views show the neutral start screen (`c:alumniStart`) instead of any form.

## Deploying to production

Owner approval is required for every production step. Never deploy the whole `force-app` tree:
it also holds retrieved reference copies of existing production metadata (the `Alumni__c` object
with its other fields, list views, web links and compact layouts, `App_Audit_Event__c`, and the
Intrepid Alumni Hub network and site). Deploying those copies would overwrite production.

1. **Use only `manifest/package-app.xml`.** It lists just the components this project created or
   changed. Dry-run first (`<prod-alias>` is the owner's production alias):

   ```
   sf project deploy start --target-org <prod-alias> --manifest manifest/package-app.xml --dry-run --test-level RunSpecifiedTests --tests GuestAccessTest --tests AlumniAppControllerTest --tests AlumniAppEndToEndTest --tests AlumniSessionServiceTest --tests AlumniTokenServiceTest --tests AlumniInviteInvocableTest --tests AlumniRevokeAccessInvocableTest --tests AlumniAuditServiceTest --tests AlumniAppStatusRefreshTest --tests AlumniCtmSmsSenderTest --tests AlumniAppPagesTest
   ```

   Fix only what the dry run reports (see the guest-profile prerequisites above), then run the
   same command without `--dry-run`. The manifest now also creates the staff-managed objects
   `Alumni_Event__c` and `Alumni_Resource__c` with their fields, tabs, list views
   (`Published upcoming`, `Published`) and page layouts (`Alumni Event Layout`, `Alumni Resource
Layout`), and the four new site pages (`/recovery`, `/events`, `/resources`, `/support`,
   inside the `site/Intrepid_Connect1` bundle), and the Task (Activity) field
   `App_Callback_Note__c` (read-only for `Alumni_App_Staff`). Events and resource records are
   data, not metadata: nothing is deployed for them (see "Alumni events and resources"). Both
   objects are Public Read Only internally (external Private); staff edit them through the
   permission set's View All / Modify All.

2. **Alumni Layout: merge by hand.** `Alumni__c-Alumni Layout` is an existing production layout
   that this project edited, so it is still not in the manifest (the two new layouts for the new
   objects are, because they are new). In production add, by hand: the
   **Send App Link** and **Revoke app access** actions, and the **Alumni Check-Ins** related list
   (Check-In Number, Check-In Date, Mood, Cravings, Wants Follow-Up, Note; sorted by date, newest
   first; no New button). Alternatively retrieve the production layout, apply those three changes
   and deploy that copy.
   **Task Layout: merge by hand too.** The repo's `Task-Task Layout` is the sandbox copy with one
   change: the read-only **App Call Back Note** field under Comments. It is not in the manifest;
   in production add that field to the Task layout(s) staff use (Setup > Object Manager >
   Task > Page Layouts), read-only.
3. **Custom metadata `Alumni_App_Setting.Default` is not in the manifest.** The repo copy has
   `Site_Base_Url__c` and `Alert_Owner_Id__c` blank on purpose, so deploying it would blank the
   live values (links stop being sent, alerts lose the configured owner). Create or edit the
   record in Setup > Custom Metadata Types > Alumni App Setting > Manage Records: `Default`,
   `Site_Base_Url__c` = that org's site URL, `Alert_Owner_Id__c` = the owner-chosen user or queue
   Id, `Sms_Enabled__c` unchecked, and optionally `Admissions_Phone__c` and
   `Alumni_Team_Phone__c` (see "Call back requests (Support)"). Do not deploy `force-app/main/default/customMetadata` to an org
   where the record is already set up.
4. **Share the report and dashboard folders with staff.** The `Alumni App` report and dashboard
   folders deploy as Public, read-only, shared with the whole organization (folder shares cannot
   target a permission set in metadata). After the deploy, in Reports and Dashboards, change each
   `Alumni App` folder's sharing to View for the alumni staff public group or role (and remove
   the organization-wide share) so only staff with `Alumni_App_Staff` see check-in data. The
   `Alumni app adoption` dashboard is dynamic (runs as the logged-in user), so each viewer only
   sees records they can access; production orgs have a limit on dynamic dashboards.
5. **Assign `Alumni_App_Staff`** to the alumni staff. It gives read access to check-ins
   (read-only: staff cannot create or edit alumni-reported data), read-only invite status, expiry
   and failed-attempt counter (staff cannot re-arm a link or reset a lockout), the Send App
   Link and Revoke app access actions, and full create/edit/delete (with View All and Modify All)
   on `Alumni_Event__c` and `Alumni_Resource__c` plus their tabs.
6. **Readings are cut at 255 characters.** `Alumni_Daily_Reading__mdt.Body__c` is read with
   `getAll()`, which returns only the first 255 characters of a long text field. Keep every body
   within 255 characters (see "Just for today readings"); the controller does not truncate or
   skip anything further, so a longer body simply shows its first 255 characters.

## Just for today readings

The Home screen shows one "Just for today" reading a day. The readings are records of the custom
metadata type `Alumni_Daily_Reading__mdt` (Title, Body, Active); 60 original seed readings
(`Reading_001` to `Reading_060`) are in `force-app/main/default/customMetadata`.

- **How the reading is chosen.** `AlumniAppController.getHome` takes the active readings in
  DeveloperName order and shows number N, where N = days since 2020-01-01 (America/Denver date)
  modulo the number of active readings. It changes at midnight Denver time with no scheduled job,
  everyone sees the same reading that day, and it wraps back to the first after the last. With no
  active reading the card is simply not shown.
- **Add a reading.** Setup > Custom Metadata Types > Alumni Daily Reading > Manage Records > New.
  Give it the next name (`Reading_061`, ...), a short Title, a Body of 2-3 short sentences and
  leave Active checked. **Keep the Body within 255 characters**: the app reads readings with
  `getAll()`, which returns only the first 255 characters of a long text field.
  `AlumniAppControllerTest.dailyReading_deployedReadingsFitWhatGetAllReturns` fails if one is longer.
- **Take a reading out** by unchecking Active (better than deleting). Adding or disabling a reading
  shifts which reading falls on which day from then on; that is expected.
- **Clinical review before launch.** The seed readings were written for this app (warm,
  non-clinical, no medical advice). Have the clinical team review and edit them before the site
  goes live.
- **Editing in production is done in Setup, not by deploy.** Records are deployed metadata, so
  edits are made in Setup > Custom Metadata Types (this needs the Customize Application
  permission, which admins have; the fields are subscriber-controlled and the records are not
  protected, so nothing blocks an admin from editing them). A deploy re-sets Title, Body and Active
  on every record it includes, overwriting edits made in Setup. `manifest/package-app.xml` lists
  the 60 seed records for the **initial** deploy only: remove those `CustomMetadata` members from
  the manifest once they are in production (keep the `Alumni_Daily_Reading__mdt` object and
  fields), so later deploys never undo staff edits. The same applies to deploying the
  `customMetadata` folder, which also holds `Alumni_App_Setting.Default` (see above).

## Reading level

Alumni-facing copy is kept at about a grade 7 reading level or lower. To check it:

```
node scripts/readability.js          # summary, plus any sentence above grade 7
node scripts/readability.js --all    # every string with its grade
node scripts/readability.js --check  # exit code 1 if a target is missed
```

The script (Node only, no network, no dependencies) collects the alumni-facing strings from the LWC
templates and copy constants, the 60 daily readings, the alumni-facing Apex text (invite email and
text message) and the resource seed script, then prints a Flesch-Kincaid grade per string and
overall. Syllables are counted with a simple heuristic described at the top of the script, so the
numbers are for comparing versions, not exact. A Jest test checks the grader and the targets.

Targets: every sentence at grade 7.0 or lower, the app average at 6.5 or lower, and 14 words or
fewer per sentence on average. Results on 2026-12-17:

|                                     | Before    | After     |
| ----------------------------------- | --------- | --------- |
| Strings found / graded as sentences | 309 / 128 | 311 / 124 |
| Overall grade (pooled)              | 3.93      | 3.26      |
| Mean grade per sentence             | 4.49      | 3.35      |
| Words per sentence                  | 9.8       | 9.1       |
| Sentences above grade 7             | 21        | 0         |

The resource seed text was updated in the script only; resources already in an org keep their
text until staff edit them.

## Alumni events and resources

Both are staff-managed records (tabs **Alumni Events** and **Alumni Resources**, available to
users with `Alumni_App_Staff`). The alumni app reads them through `AlumniAppController` only; the
site guest has no access to either object.

- **Add an event.** Alumni Events tab > New. Fill in Title and Start (required), and optionally
  End, Location, Category (Meeting, Social, Workshop or Other; drives the filter chips),
  Description (plain text, up to 2,000 characters, shown under Details) and Link (shown as
  "Learn more" only when it starts with `https://`). Tick **Published** when it is ready: only
  published events that have not ended appear, soonest first, at most 50: an event with an End
  stays until it ends (so one in progress still shows); one without an End stays for the whole
  America/Denver day it starts on.
  Times are stored in UTC as usual; each alumnus sees them in their own browser's time zone,
  labelled with the zone (for example "6:30 PM MST"). The **Published upcoming** list view shows
  what alumni currently see. Untick Published to take an event down.
- **Add a resource.** Alumni Resources tab > New. Title (required), a one-sentence Description,
  Category (Urgent help, Community and meetings, Daily life, Other), URL (shown as an "Open"
  button only for `https://` links; opens in a new tab), Phone (shown as a "Call" button) and
  Sort Order (lowest first within its category; blank goes last). Tick **Published**. The page
  lists the other categories in that order and Urgent help last, at most 100 (the limit is
  applied after the category order, so Urgent help is never cut). The Urgent help group always
  starts with a built-in "988 Suicide & Crisis Lifeline" row ("Call 988", tel:988), even with no
  records or while the page is loading. A published resource is treated as the same 988 line,
  and not repeated, when its phone is 988, its title contains 988 or its link is on
  988lifeline.org. Descriptions are shown in full (they wrap). There is no help banner at the
  top of the page.
- **Sample data (sandbox only).** `scripts/apex/seedAlumniResources.apex` inserts six generic
  public resources (988 Lifeline, SAMHSA National Helpline, AA meeting finder, SMART Recovery,
  211, FindTreatment.gov). It refuses to run in production and skips titles that already exist:
  `sf apex run --target-org sbx --file scripts/apex/seedAlumniResources.apex`. It is not
  metadata and not in the manifest. No events are seeded.

## Call back requests (Support)

`requestCallback` creates one Normal-priority Task, subject "Alumni app call back requested", due
today (America/Denver), related to the alumni record. The Task Comments (Description) hold only
neutral facts, for example "Call back requested: Admissions, best time morning" (choices:
Coordinator, Alumni team or Admissions; Morning or Afternoon, both within business hours). The
alumnus's optional note (up to 255 characters) goes only in the Task field **App Call Back Note**
(`App_Callback_Note__c`, read-only for staff), because the Task assignment email can include the
Comments. Activities do not allow long text area fields, so the field is a Text Area (255). The
note never goes in the subject, the Comments, the audit trail (`ALUMNI_APP_CALLBACK_REQUESTED`
records who and when only) or logs.

- **Routing is the same as check-in alerts** for all three choices: the active coordinator, then
  the active record owner, then `Alumni_App_Setting__mdt.Default.Alert_Owner_Id__c`; when nobody
  can take it (or the Task insert fails, audit `ALERT_FAILED`), no Task is created, the record's
  App Alert Unrouted flag is set (audit `ALERT_UNROUTED`), and the alumnus is told plainly that
  the request was not sent and no one has been asked to call yet, with 988 for help now. The
  screen says "Request sent" only when a Task exists. Admissions and Alumni team requests therefore also go to the coordinator
  first; the description says who was asked for, so the coordinator can pass it on. A separate
  configurable queue per choice is not built yet.
- **Limit.** At most three call-back Tasks due today (America/Denver) and still open per
  alumnus. A further request creates nothing, audits `ALUMNI_APP_CALLBACK_LIMITED` and tells the alumnus
  "We already have your request". Completing one of the day's Tasks frees a slot. Requests that
  could not be routed create no Task, so they do not count toward the limit: they are uncapped,
  but each one still needs a valid, identity-verified session and is audited.
- The Support page shows, in this order: the coordinator's name and hours (with Call and Text
  links when the coordinator is an active user with a work Phone on their User record), the
  **Admissions team** and **Alumni team** rows in one list under "Admissions" (headed "Alumni
  team" when only that number is set), the call back form, and last a quiet "In an
  emergency" section (Call or text 988, Call 911 if you are in danger) above the notice that the
  app is not monitored 24/7.
- **Admissions and Alumni team numbers.** Set them per org by hand in Setup > Custom Metadata
  Types > Alumni App Setting > Manage Records > `Default`: **Admissions Phone**
  (`Admissions_Phone__c`) and **Alumni Team Phone** (`Alumni_Team_Phone__c`), both optional.
  `getSupport` returns them as `admissionsPhone` / `alumniTeamPhone` (null when blank). A row is
  shown only when its number has digits, so the app never shows a Call button without a number.
  The repo copy of the `Default` record leaves both blank, and the record is not in the manifest
  (see "Deploying to production"), so a deploy never sets or clears them. The two fields themselves are in
  `manifest/package-app.xml`.

## Revoking app access

Staff use the **Revoke app access** action on the alumni record (flow `Revoke_Alumni_App_Access`,
class `AlumniRevokeAccessInvocable`). It revokes every app session and every unused (Pending)
link of that alumnus, sets `App_Status__c` to `Revoked` and writes an `APP_ACCESS_REVOKED` audit
event. While the status is `Revoked`, the app refuses that alumnus everywhere (session check,
date-of-birth check and link redeem all return the same neutral "link expired" result), no Apex
overwrites the status, and **Send App Link refuses** to create a new link. Re-inviting is a
deliberate staff decision: change App Status from `Revoked` by hand first, then send a new link.
