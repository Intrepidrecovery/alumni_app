# Intrepid Connect: handoff (2026-12-17)

## Start here (instructions for the next session)

You were told to read this file. Do this, in order:

1. Read this whole file, then `README.md`. Skim `docs/test-log.md` and `docs/handoff/rulings-and-deferred.md`.
2. **Hard rules (the owner set these):**
   - Use only the Developer sandbox for every `sf` command: `--target-org sbx` (user `kyle@apexwellness.com.alumniapp`).
   - Production alias `main` (Apex Wellness Group) is the CLI default. **Never deploy or write to it without the owner's explicit approval.** Read-only at most.
   - No real SMS or email to alumni. `Sms_Enabled__c` stays false. Synthetic test data only; clean up test data.
   - Dry-run (`--dry-run`) before every real deploy. Never use `git commit --no-verify`.
   - Do not publish a production site without the owner's approval. Compliance (HIPAA, 42 CFR Part 2) sign-off is needed before any real alumni get a link.
   - Never put personal details (owner email, names, phone numbers) in requests to outside services.
3. **Check access first:** run `sf org list` and confirm `sbx` is connected. If not, tell the owner and stop; do not reconnect to production.
4. Confirm the repo is at the latest commit (`git log --oneline | head`) and run `npm test` (Jest) before changing anything.
5. Then ask the owner what they want to do today. Likely next steps: prepare the production dry run and deploy steps (README "Deploying to production"), decide the 988 "Text" button, refresh the static preview, verify that Salesforce changes show in the app and that the daily status job ran, get a fresh demo link.
6. The owner needs to supply: the real Admissions and Alumni team phone numbers, compliance's answer on the consent text, and the production site URL.
7. Work on a feature branch and push there unless the owner says to use `main`. Do not open a pull request unless asked.

Alumni app for Intrepid Recovery on Salesforce Experience Cloud (LWR). Alumni are not Salesforce users. Each gets a personal expiring link. Read `README.md` first for setup and the production deploy hazards.

## State

- **Built and deployed to the Developer sandbox `AlumniApp` (CLI alias `sbx`) only.** The sandbox site "Intrepid Connect" is Live at
  `https://apxwellnessgrp--alumniapp.sandbox.my.site.com/connect` (the Network's URL prefix is `connectvforcesite`, which redirects to `/connect`; the link setting must use `/connect`).
- **Nothing is deployed to production.** Production alias `main` (Apex Wellness Group, org 00D5f000002083JEAQ) is the CLI default. **Never deploy or write to it without the owner's explicit go-ahead.** Always pass `--target-org sbx`.
- Owner confirmed the demo link works on a phone.
- Tests (last runs, sbx): Apex 170/170 on the 11 app test classes, manifest check-only 229/229 components and 169 tests, Jest 150/150, layout check 120/120.

## Screens

Sign-in by link, identity check (date of birth), first-run consent, Home (Just for today, two stat rings, coordinator, check-in button hidden after check-in), Check-in, Recovery, Events, Resources, Support. Compact, mobile-first, 44px tap targets, 7th-grade reading level (`scripts/readability.js`).
Guest surface: eleven `@AuraEnabled` methods on `AlumniAppController` only (enforced by `GuestAccessTest`).

## Demo data in sandbox (synthetic)

- "Demo Alumnus", DOB 1990-01-15, phone 555-010-0199, coordinator = the sandbox user, 2 events, 6 resources (`scripts/apex/seedAlumniResources.apex`).
- Fake Admissions/Alumni team numbers 555-0142 / 555-0143 are on the **sandbox** `Alumni_App_Setting.Default`. The repo copy is blank. Clear them before any real use.
- New link for the demo user: anonymous Apex `AlumniTokenService.createInvite(alumniId, 'SMS')` prints a raw token. Link is `<Site_Base_Url__c>/start#t=<token>`. Single use, 72 h. Nothing is sent.
- `Sms_Enabled__c` stays false. Sandbox email is system-only.

## Before real alumni get a link (owner / launch decisions)

1. Compliance sign-off (HIPAA, 42 CFR Part 2). **Consent text was reworded for plain language: needs compliance review.** Also the privacy policy (owner wants coordinator-visibility wording there, not in the app).
2. Enter real Admissions and Alumni team phone numbers on `Alumni_App_Setting.Default` in each org. Rows stay hidden when blank.
3. Decide the 988 "Text" button on Support (kept; its tap area is narrower than the 911 row).
4. Set `Alert_Owner_Id__c`; staffing/SLA for support requests (624 alumni have no coordinator).
5. Clinical review of the 60 original "Just for today" readings.
6. Production deploy per README "Deploying to production": new components only, `manifest/package-app.xml`, **mandatory dry run**, hand-merge Alumni and Task layouts, guest profile lists ~1,069 sandbox fields, set the production `Site_Base_Url__c`, share report/dashboard folders to staff, then publish the production site (owner approval).
7. Open items: session storage is `sessionStorage` (closing the tab signs out), staff read access to `App_Audit_Event__c`, invite email From line, link-scanner "tap to open" step, org time zone Eastern vs Mountain for the 06:00 status job.

## Not verified

Real-phone checks beyond the owner's first look: Poppins on the live LWR site, iOS safe-area, screen readers, assignment emails for call-back and alert Tasks from guest context, 300-request burst, real email/SMS delivery, the scheduled status flow's first run (`Alumni_App_Status_Refresh`, first run 2026-12-17 11:00Z), and live data refresh in the browser (reads are live by design and Apex-tested).

## Where things are

- `docs/superpowers/specs/` design spec, `docs/superpowers/plans/` build plan, `docs/test-log.md` verified vs not verified.
- `docs/handoff/` rulings and deferred minors, last build report and review.
- `scripts/` seed, readability, layout checks. `manifest/package-app.xml` production package.

## Process rules the owner set

No real SMS/email to alumni; synthetic data only; no `--no-verify`; dry-run before each real deploy; imitate Intrepid Recovery design system (navy/gold, Poppins); readings are original text.
