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

The site guest user's profile is `Intrepid Connect Profile` (the guest of Site `Intrepid_Connect1`, path `/connect`). It may run `AlumniAppController` only. It has no object or field access, and the only Visualforce pages it can open are the five error pages. `GuestAccessTest` enforces all of this. Before deploying to any org, especially production:

1. **The site must exist first.** `GuestAccessTest` and `AlumniAppControllerTest.submitCheckIn_worksAsAlumniSiteGuestUser` look up the guest through `Site.Name = 'Intrepid_Connect1'`, and they expect the profile name `Intrepid Connect Profile`. In an org without that site (scratch org, CI validation) these tests fail by design. Create the Experience Cloud site before deploying with tests.
2. **Always dry-run against production before a real deploy.** For example: `sf project deploy start --target-org main --dry-run --test-level RunSpecifiedTests --tests GuestAccessTest ...`. The profile file lists about 1,069 fields as `readable=false, editable=false`, and that list was taken from the sandbox. A deploy fails if any of those fields does not exist in the target org, so remove those entries before the real deploy. The real deploy also needs the owner's approval.
3. **Clean up leftover field permissions by hand.** The Metadata API cannot remove every guest field permission. In the sandbox, 5 rows survived the profile deploy and were deleted through the API: `ApprovalWorkItem.AssignedTo`, `Case.Source`, `ContactPointConsent.ContactPointTypeConsent`, `Event.LocationId` and `LiveChatTranscript.LocationId`. After deploying the profile, find any leftovers with:

   ```
   sf data query --target-org <org> -q "SELECT Id, SobjectType, Field, PermissionsRead, PermissionsEdit FROM FieldPermissions WHERE Parent.Profile.Name = 'Intrepid Connect Profile' AND (PermissionsRead = true OR PermissionsEdit = true)"
   ```

   Then delete each row with `sf data delete record --target-org <org> --sobject FieldPermissions --record-id <Id>`. `GuestAccessTest.guestProfile_hasNoObjectOrFieldPermissions` fails until no rows are left.

4. **New fields are not covered automatically.** The explicit-false list only covers fields that existed when it was generated. A custom field created later can default to guest-visible. `GuestAccessTest` is the guard: run it after adding fields, and add an explicit-false entry, or remove the access, for any field it reports.
5. **Set `Site_Base_Url__c` in each org.** `Alumni_App_Setting__mdt.Default.Site_Base_Url__c` is blank in the repo on purpose, so that a sandbox URL never reaches production. Set it in each org to that org's site URL, which you can find from `SELECT Domain.Domain, PathPrefix FROM DomainSite WHERE Site.Name = 'Intrepid_Connect1'` (the sandbox value is `https://apxwellnessgrp--alumniapp.sandbox.my.site.com/connect`). Invites are refused while the field is blank. Redeploying `customMetadata` from the repo blanks it again.
6. **Login, registration and password routes stay.** LWR will not delete the login, self-register, forgot-password or check-password routes, or make them private. Their views show the neutral start screen (`c:alumniStart`) instead of any form.
