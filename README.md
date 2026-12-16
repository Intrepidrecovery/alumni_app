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
