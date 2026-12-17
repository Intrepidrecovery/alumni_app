# Review: compact redesign, plain-language copy, Support/Resources change request (fec8e7f..bcbca4d)

Read-only review. No files changed except this report. No `sf` commands run.

## Verdict

No Critical findings. The change request is implemented as specified, with one disclosed deviation on the 988 row and a few copy and UX points that need a product owner or compliance decision.

## Requirement check

1. **Support order.** OK. The page reads: title, coordinator row, Admissions, Alumni team, call back card, then "In an emergency" last.
   - The emergency section sits outside `isReady`, so it also shows while loading, on error and when the link has run out (alumniSupport.html:222-273).
   - The not-monitored notice text is unchanged from fec8e7f.
   - There is no banner on Support or Resources. The `.ir-help` markup is gone from every template.
   - Resources always ends with the built-in 988 row (alumniResources.js:15-24 and 125-139).
2. **getSupport.** OK.
   - It reads `Alumni_App_Setting__mdt.getInstance(SETTING_RECORD)` and passes the value through `blankToNull` (AlumniAppController.cls:~1009-1020).
   - No new `@AuraEnabled` method. Only two `@AuraEnabled` DTO fields were added, and GuestAccessTest is unchanged.
   - The repo Default record (customMetadata/Alumni_App_Setting.Default.md-meta.xml) has no phone values and is not touched by the diff. The only 555 numbers are inside Apex and Jest tests.
   - The manifest lists both fields, and the README is updated.
3. **Check-in support panel.** OK.
   - 988 call, 988 text, 911 and the not-monitored notice are all intact; only the heading and the 911 wording were simplified.
   - All five Support callback messages and both check-in failure messages still end with 988.
   - NOT_SENT and failure copy still say plainly that nothing was sent.
4. **Consent and first-run copy.** Facts are kept, with small shifts (see Important #2). The 988 and not-monitored disclosures are all still present.
5. **Home and layout.** OK.
   - Home order: greeting, Just for today, stats row (recovery and check-in), coordinator row with Contact, Sign out.
   - The FAB shows only when `!checkedInToday` (alumniHome.js:126). The Quick access tiles are removed.
   - `.ir-row` has a 56px minimum height, and `.ir-icon-btn` and pills are 44px minimum.
   - The overflow claims are plausible. Rows use `min-width:0` and `overflow-wrap:anywhere`.
6. **Tests, script and safety.** OK.
   - The tests assert real DOM order, hrefs and copy.
   - `scripts/readability.js` only reads files: no network, no child_process, no writes.
   - The diff has no secrets and no publish or production deploy steps.

## Critical

None.

## Important

1. **The Support 988 row is not a single full-width link** (alumniSupport.html:229-251, alumniSupport.css:128-138).
   - A 44px "Text" sms:988 button takes space at the end of the row, so the tel:988 link is narrower than the 911 link.
   - The row is still at least 56px tall. The implementer disclosed this, and it keeps one-tap texting.
   - It deviates from the "full-width" requirement, so the product owner needs to accept it or have the `text-988` anchor removed.
2. **Consent and other wording need compliance review.** These are small meaning shifts:
   - **alumniFirstRun.html:17-20.** "Intrepid Connect keeps your check-ins private" became "Your check-ins are private". The party that keeps them private is no longer named. "so they can support you" became "They use them to support you", which is a slightly broader statement of use. The checkbox label is unchanged, and the new Jest test pins the exact text.
   - **scripts/apex/seedAlumniResources.apex.** "confidential" became "private" twice; confidential has a specific meaning for the 988 and SAMHSA services. "Find licensed treatment facilities" became "Find treatment places", so "licensed" was dropped. This text is in the seed script only, and records already in an org keep the old text.
   - **alumniSupport.js:40-43.** "Someone will reach out" became "We will call you back". That is a firmer promise of a phone call.
   - **alumniCheckIn.js:26-28.** "so your coordinator hasn't seen it yet" became "Nothing was sent." Same meaning, and arguably safer.
3. **Resource descriptions are cut to one line** (alumniResources.html:65 and 88 use `.ir-row__desc`, which has `white-space:nowrap; text-overflow:ellipsis` at alumniTheme.css:406-414).
   - Seed descriptions such as "Free and private help to find treatment. Open 24/7, in English and Spanish." will be cut at 320-390px, hiding the 24/7 and Spanish facts.
   - There is no way to see the full text, except that screen readers get it.
   - The harness checked truncation only for titles and buttons. Suggest `ir-row__desc--wrap` for resources.

## Minor

1. **The Alumni team line is its own group, not inside Admissions** (alumniSupport.js:192-217). Its h2 is "Alumni team" rather than a row in the "Admissions" group. With no coordinator, the team row replaces the coordinator row but renders after Admissions (alumniSupport.html:31 and 75), so the page then starts with Admissions.
2. **The built-in Resources 988 row is tel: only** (alumniResources.js:15-24). Its description says "Call or text, day or night.", but it has no sms:988 action. The 911 line is no longer on Resources at all, which the requirement allows.
3. **Duplicate 988 check uses the phone only** (alumniResources.js:133). A published 988 resource that has only a URL (988lifeline.org) is not de-duplicated and shows next to the built-in row.
4. **One Apex test is nearly tautological** (AlumniAppPagesTest.cls:~873-896). `getSupport_readsTheLinesFromTheDefaultSetting` repeats the implementation's blank-to-null logic against whatever the org holds; in a clean org it only proves null equals null. The two override-based tests carry the real coverage.
5. **Dead CSS.** `.ir-help*` rules (alumniTheme.css:480-530) are no longer used by any template. The `.support*` rules are still used by check-in.
6. **Home hours are hard-coded** (alumniHome.js:18). `BUSINESS_HOURS` is a client constant duplicated from Support and Apex, so it can drift (disclosed).
7. **Comment layout** (alumniResources.js:38-44). One doc-comment line runs past the formatter width. Cosmetic only.

## 168 vs 169 test count

The 11 classes hold 179 `@IsTest` annotations. Subtracting the 11 class-level ones leaves **168 test methods**, which matches the deploy validation.

AlumniAppEndToEndTest has a `@TestSetup` method (line 34). `sf apex run test` reports test-setup methods as their own result row (ApexTestResult with IsTestSetup), while deploy RunSpecifiedTests counts test methods only. The extra row in the test run (169) is almost certainly that `@TestSetup` method. No test is skipped, and no class is left out of RunSpecifiedTests. There is no `SeeAllData` anywhere.
