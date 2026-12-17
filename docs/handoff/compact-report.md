# Compact design + plain language + Support/Resources change request: report

Status: DONE_WITH_CONCERNS (the concerns are listed at the end).
Branch main, base fec8e7f. All sf commands used `--target-org sbx`. `main` (production) was not touched. The site was not published. No SMS or email was sent. Only synthetic data was used.

## Commits (on top of fec8e7f)

| Hash    | What                                                                                                                                                                                                                   |
| ------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 467c9f1 | scripts/readability.js (Flesch-Kincaid, no dependencies) and grader unit tests                                                                                                                                         |
| 0a2aed2 | Compact scale in alumniTheme (tokens, buttons, cards, stats, list-row classes) and alumniShell (brand, content padding, 56px tabs)                                                                                     |
| 726867f | Compact list views and plain-language copy on every screen; Home tiles removed; coordinator row with Contact; tests updated                                                                                            |
| fddc469 | Simpler daily readings (7 records) and resource seed text; Jest check of the reading-level targets                                                                                                                     |
| f506ddf | Fit fixes from the 320-1024px layout check (tab labels at ≤400px, desktop top nav, wrapping hours, icon-only Call ≤360px)                                                                                              |
| 2f2d73c | README "Reading level" section                                                                                                                                                                                         |
| 79c97c6 | Change request: Admissions_Phone__c and Alumni_Team_Phone__c (optional Phone, on Alumni_App_Setting__mdt); getSupport returns admissionsPhone/alumniTeamPhone (null when blank); manifest; Apex tests                  |
| f7c2ab9 | Change request: Support order and emergency section last, no banners; Resources Urgent help group last with a built-in 988 row; Jest tests; the readability script reads row title and description as separate strings |
| 07aa51d | README: Support/Resources order, the two setting phone fields                                                                                                                                                          |
| 3fb7458 | 988 emergency row wraps the Lifeline name; shorter built-in 988 description (found by the 320px check)                                                                                                                 |
| bcbca4d | README reading-level numbers refreshed                                                                                                                                                                                 |

## Verification (final state, HEAD bcbca4d)

- Jest (`npx sfdx-lwc-jest`): 15 suites, 147 tests, all pass. This was 136 at the start.
- eslint over the lwc and scripts folders: clean. The pre-commit hook (prettier, eslint, related jest) passed on every commit, and --no-verify was never used.
- Readability (`node scripts/readability.js --check`): passes.
- sbx deploys. Each was run as a dry-run first, then for real:
  - Compact build:
    - Dry-run 0AfkI0000005ub3SAA, real 0AfkI0000005ucfSAA (12 LWC bundles + 7 reading records).
  - Change request:
    - Dry-run 0AfkI0000005p0JSAQ, real 0AfkI0000005usnSAA.
    - Components: AlumniAppController, AlumniAppPagesTest, the 2 fields, alumniSupport, alumniResources.
    - RunSpecifiedTests over AlumniAppPagesTest, GuestAccessTest and AlumniAppControllerTest: 92 passed, 0 failed.
  - Final LWC fix:
    - Dry-run 0AfkI0000005p9ySAA, real 0AfkI0000005sSoSAI.
- Apex, the 11 app test classes (AlumniAppControllerTest, AlumniAppEndToEndTest, AlumniAppPagesTest, AlumniAppStatusRefreshTest, AlumniAuditServiceTest, AlumniCtmSmsSenderTest, AlumniInviteInvocableTest, AlumniRevokeAccessInvocableTest, AlumniSessionServiceTest, AlumniTokenServiceTest, GuestAccessTest):
  - Run 707kI000000zDME: 169 ran, 100% pass. It was 165 at the start, plus 1 earlier and 3 new getSupport tests.
  - AlumniAppController coverage is 97%.
  - GuestAccessTest.guestUser_canCallOnlyAlumniAppController passes (still eleven methods).
- Manifest check-only (`sf project deploy validate --manifest manifest/package-app.xml`, RunSpecifiedTests over the same 11 classes):
  - 0AfkI0000005uhWSAQ Succeeded, components 229/229, tests 168 passed, 0 failed.
  - The earlier compact-only validation was 0AfkI0000005uftSAA at 227/227. This one has 2 more because of the 2 new fields.
  - The validation reports 168 tests where the test run reports 169. I did not find out why.
- Playwright layout harness (scratchpad compact/run.js):
  - How it works: it renders the real LWC DOM (flattened from jest) with the real CSS and Poppins.
  - Coverage: 24 states × 5 widths (320/360/390/900/1024) = 120 checks, 0 failing.
  - It checks:
    - horizontal overflow
    - tap targets ≥44px (inline crisis links are checked for height too)
    - truncated tab labels, row titles and buttons
    - nothing under the fixed tab bar or FAB at scroll end
    - Support: emergency rows ≥56px tall and as wide as their list, emergency section last on the page, and no `.ir-help` banner anywhere
  - Measured emergency rows at 390px: the 988 row is 356×58 and the 911 row 356×57 (each link 264×58 and 356×56). At 320px the 988 row is 286×78 because the name wraps.
  - Screenshots: /tmp/claude-0/s/655620326106/scratchpad/compact/*.png (full page plus `-end` viewport shots for mobile widths).
  - Output: /tmp/claude-0/s/655620326106/scratchpad/compact/harness-output.txt and report.json.

## Reading level (same script for both)

|                         | Before (fec8e7f) | After     |
| ----------------------- | ---------------- | --------- |
| Strings found / graded  | 309 / 128        | 312 / 125 |
| Overall grade (pooled)  | 3.93             | 3.19      |
| Mean per sentence       | 4.49             | 3.25      |
| Words per sentence      | 9.8              | 9.1       |
| Sentences above grade 7 | 21               | 0         |

The full lists are in /tmp/claude-0/s/655620326106/scratchpad/compact/readability-before.txt and readability-after.txt. The safety wording and the honest-failure messages were kept: every failure says nothing was sent and gives "call or text 988". No copy says the coordinator sees or reads check-ins.

**Compliance review flag:** the first-run consent text was shortened. The new text: "Your check-ins are private. Only your alumni coordinator and the Intrepid Recovery alumni team can see them. They use them to support you. You can stop using the app at any time." It keeps the same facts, but a compliance reviewer should approve it before go-live.

## Product-owner change request (Support / Resources)

1. Banners. The "Need help now?" banner is gone from Resources and from the top of Support. The always-render-banner behaviour and its tests were removed.
2. The Support page now reads, top to bottom:
   - the page title
   - "Your coordinator" (name, hours, Call/Text)
   - "Admissions" with the "Admissions team" row, "Direct line" and Call (tel:)
   - "Alumni team", same pattern
   - "Ask for a call back"
   - last, "In an emergency": a 988 row (tel:988, "Call or text 988" / "Suicide & Crisis Lifeline") and a 911 row (tel:911, "Call 911 if you are in danger"), with the exact not-monitored notice under them
     The call-back failure and confirmation messages still mention 988. With no coordinator and no alumni team line, the existing "Intrepid alumni team" fallback row still shows. With no coordinator but an alumni team line, the team row takes its place.
3. No invented numbers.
   - Admissions_Phone__c and Alumni_Team_Phone__c are optional Phone fields, SubscriberControlled.
   - getSupport returns admissionsPhone and alumniTeamPhone, null when blank. No new @AuraEnabled method; the guest surface test still lists eleven methods.
   - The UI uses phoneDigits. A line without digits is hidden together with its group, so a Call button never appears without a number.
   - Both fields are in manifest/package-app.xml.
   - The README documents setting them per org by hand. The Default record is not in the manifest.
   - **sbx only:** I set the fake test numbers 555-0142 (admissions) and 555-0143 (alumni team) on the sbx Default record. I did this by deploying a retrieved copy from the scratchpad; Site_Base_Url__c and the other values were kept, as confirmed by SOQL. The repo copy of the Default record stays blank (it has no value for either field). **Clear these two values in sbx before any real use.**
4. Resources:
   - No banner.
   - An "Urgent help" group is always LAST. It starts with a built-in "988 Suicide & Crisis Lifeline" row (tel:988).
   - Published urgent items follow it, and a published 988 resource is not repeated.
   - The row shows with no resources, while loading, on error, when the link has run out and with no session; Jest tests cover each case.
   - The seed data is unchanged by this request.
5. The check-in confirmation support panel (988/911 + notice) was not changed: git diff of alumniCheckIn between 2f2d73c and HEAD is empty.
6. Tests:
   - Apex: getSupport returns the lines when set, returns null when blank or whitespace, and reads the Default setting.
   - Jest Support: rows appear in order (coordinator, admissions, alumni team, 988, 911); a row without a number is hidden; both groups are hidden when blank; the emergency section is last with the notice as its last child; there is no top banner.
   - Jest Resources: no banner; the 988 row is last in every state; no duplicate 988.
   - Harness: the emergency rows are ≥56px tall and full width.

## Deviations from the mock and the requests

- **Support 988 row:** a small 44px "Text" button (sms:988) sits at the end of the 988 row, so texting 988 stays one tap away, as it was in the old banner. The row itself (the li) is full width. The 988 link area is narrower than the full row by the button width, while the 911 row link is full width. If the owner wants two plain full-width links, remove the `text-988` anchor in alumniSupport.html.
- **Recovery order:** ring, milestones, date, dots. The mock had the dots before the date. The LWC compiler forbids duplicate ids across if/else branches, so I used one date section.
- **Events:** row titles are spans inside the toggle buttons (no h2 per event).
- **Desktop top nav:** I made a small change (`li{flex:none}`). It fixes labels like "Recov…" that were already cut off before this work.
- **Home coordinator hours:** they come from a client constant, because getHome does not return them.
- **Resource seed text:** simplified in the script only. Resource records already in sbx keep their old text.
- **Readability script:** it now reads list-row titles and descriptions as separate strings, as they are displayed. Before/after numbers were recomputed with the final script.

## Not verified

- The real Experience Cloud/LWR runtime in a browser, including Poppins from the static resource on LWR. The harness uses jest-rendered DOM with the CSS inlined, not the live site.
- Screen readers (VoiceOver/TalkBack). Accessibility was checked only through DOM structure, aria-labels and the Jest assertions.
- The iOS safe-area inset and real devices.
- getSupport returning the sbx fake numbers end to end through a real alumni session. Only the Apex tests (which read the org Default record) and the jest/harness mocks cover it.

## Review fixes (compact-review.md)

Commits: 794b10f, f7c497e, 39252c1, a5b66ea, 36178a7, 9b334ba, 7ad1604.

1. **Resource descriptions are shown in full.**
   - All resource descriptions use `.ir-row__desc--wrap`, so "24/7" and "in English and Spanish" are never hidden.
   - At ≤360px, a row that has a Call button drops its chevron so the text has room.
   - Jest checks that every description uses the wrapping class.
   - The harness now fails any `.ir-row__desc` whose scroll width or height is larger than its box. I sanity-checked it: with the old one-line style it flagged 4 clipped descriptions at 320px, and with the fix it flags 0.
2. **Safer wording restored.**
   - Call-back confirmation: "Request sent. Someone will reach out during business hours. Need help sooner? Call or text 988." The "already requested" message uses the same "Someone will reach out" wording.
   - Consent: "Intrepid Connect keeps your check-ins private. Only your alumni coordinator and the Intrepid Recovery alumni team can see them. They see them so they can support you. You can stop using the app at any time." It grades 6.3. It still needs compliance sign-off.
   - Seed text:
     - 988: "...It is free and confidential."
     - SAMHSA: "Free and confidential help to find treatment. Open 24/7, in English and Spanish."
     - FindTreatment.gov: "Find licensed treatment centers near you." "Facilities" alone grades 8.4, so I used "centers". This changed the seed script only; records already in sbx are unchanged.
   - Reading-level check still passes: overall 3.26, mean 3.35, 9.1 words per sentence, 0 sentences above grade 7.
3. **Resources 988 row.**
   - The description now reads "Call 988, day or night.". It has no text action, and Jest checks that there is no sms: link.
   - A published 988 resource is de-duplicated when its phone is 988, its title contains "988" or its URL is on 988lifeline.org. A Jest test covers a resource with a link but no phone.
4. **Cleanup.**
   - The unused `.ir-help*` CSS is removed; no template references it.
   - `BUSINESS_HOURS` now comes from one shared source, `c/alumniSession`, used by Home and as the Support fallback. It still mirrors the Apex constant `AlumniAppController.BUSINESS_HOURS`, because getHome does not send the hours.
   - The overlong doc comment in alumniResources.js is shortened.
   - Apex test seam: `setSupportSettingForTest(Alumni_App_Setting__mdt)` replaces the phone-string override.
     - The tests pass in-memory setting records with specific fixture values through the real getSupport mapping.
     - The tautological test is replaced by two tests: one with no setting record, which expects null lines and the business hours, and one org smoke test, which checks that a line is never blank.
     - CMT records cannot be inserted in tests, so `getInstance('Default')` itself is still covered only by the smoke test.
5. **Support.**
   - The 988 Text button is left as is, pending the owner's decision.
   - The Alumni team row now sits in the same list as Admissions team, under the "Admissions" heading. The heading reads "Alumni team" when only that number is set.
6. **The 168 vs 169 test-count gap is explained** (reviewer's finding): the test run lists the AlumniAppEndToEndTest `@TestSetup` method as its own row, and the deploy count does not.

Verification after the fixes:

- Jest: 15 suites, 150 tests, all pass. eslint is clean.
- sbx dry-run 0AfkI0000005sZHSAY, then deploy 0AfkI0000005uMYSAY. Components: AlumniAppController, AlumniAppPagesTest, alumniSupport, alumniResources, alumniTheme, alumniSession, alumniHome, alumniFirstRun. Specified tests: 93 passed, 0 failed.
- 11 app Apex test classes: run 707kI000000zBvC, 170 ran (169 test methods plus the @TestSetup row), 100% pass. AlumniAppController coverage is 97%. GuestAccessTest passes.
- Harness: 120 checks, 0 failing, now including the description-clipping check.
- Manifest check-only (RunSpecifiedTests, 11 classes): 0AfkI0000005vAXSAY Succeeded, 229/229 components, 169 passed, 0 failed.
