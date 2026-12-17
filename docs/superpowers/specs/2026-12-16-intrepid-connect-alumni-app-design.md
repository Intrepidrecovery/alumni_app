# Intrepid Connect — Alumni App: Design

Status: DRAFT for approval · Date: 2026-12-16 · Approach chosen by Kyle: **A (Experience Cloud LWR site + personal links)**

## 1. Intent and why

Give every Intrepid alumnus one friendly, mobile-first place to check in, track their recovery, find resources and events, and talk to their alumni coordinator. Staff get the other half: a live view in Salesforce of who is checking in, who is struggling, and who has gone quiet.

The point is **engagement between touchpoints**. Today, contact is coordinator-initiated phone/text. If alumni want to open the app (a sobriety counter, a 10-second check-in, a person who answers), staff see silence and struggle early and can reach out sooner.

## 2. Goals / non-goals / anti-goals

**Goals**

- Alumni open a personal link from a text or email and are in. No username/password, no Salesforce account.
- Daily check-in under 30 seconds; sobriety counter and milestones; goals; events; resources; secure messaging and "request support".
- Every check-in, login, message and support request lands on the `Alumni__c` record and rolls up into dashboards.
- Staff can answer: who is active, who checked in last, who is lapsing, who is struggling, who was never invited.

**Non-goals (v1)**

- No clinical records, treatment notes, insurance, billing or payment-plan data shown to alumni.
- No native mobile app / push notifications (installable web app only; reminders by SMS/email).
- No 24/7 crisis monitoring; no peer-to-peer chat or public alumni directory.
- No per-alumnus Salesforce licences.

**Anti-goals (a failure even if it "works")**

- Guilt-based streaks or shaming on missed days.
- Any SMS/email that reveals treatment or recovery status to someone who sees the lock screen.
- A link that works for the wrong person, or forever.
- Staff assuming the app is a crisis line.

## 3. Constraints found in the org (read-only recon, 2026-12-16)

- `Alumni__c` has 3,111 records: phone on 2,579, email on 1,020, `Last_Checkin_Date__c` on 736, `Sobriety_Date__c` on only 7. 2,487 have a coordinator.
- Useful existing fields: `Phone_Number__c`, `Alumni_Email__c`, `Preferred_Contact_Method__c`, `SMS_Opt_Out__c`, `Alumni_Coordinator__c`, `Current_Sober_Days__c`, `Sobriety_Milestone_*`, `Last_Checkin_Date__c`, `Next_Follow_Up_Date__c`, `Relapse_Risk_Rating__c`, `ROI_On_file__c`.
- Existing related objects: `Sobriety_Log__c`, `Alumni_Follow_Up_Record__c`, `Alumni_Group__c`, `Alumni_Group_Member__c`, `SMS_Message__c`, `CTM_Text__c`, `App_Audit_Event__c`.
- Six Experience sites exist, all "UnderConstruction" (incl. "Intrepid Alumni Hub", `alumnivforcesite`).
- Licences: no Customer Community / External Apps. Guest User 25 (8 used). Integration 5. Hence guest-site approach.
- Salesforce restricts guest users by design; all alumni data access must go through our own Apex with token checks.
- Data is recovery-related: HIPAA applies; 42 CFR Part 2 likely applies to substance-use treatment records. Compliance sign-off is a gate before any real alumni data is exposed.

## 4. Approaches considered

|                | What                                                                                      | Trade-off                                                                             |
| -------------- | ----------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| **A (chosen)** | Experience Cloud LWR site, guest user, personal expiring links, custom Apex session layer | All data stays in Salesforce; no per-user cost; we own link/session security; no push |
| B              | Separate web app calling Salesforce through an integration user                           | Most design freedom, real push; second system to host, secure, audit                  |
| C              | Hybrid public + gated sections                                                            | Folded into A as a design detail                                                      |

## 5. Experience design (screens)

Mobile-first, desktop-responsive; bottom tab bar on phone, top nav on desktop. Visual language follows the approved mockup: deep teal/navy, mountain imagery, calm, warm, large touch targets.

1. **Home**: "Welcome back, {first name}", days-in-recovery ring with next-milestone countdown, Daily Check-In card, quick tiles (My Recovery, Events, Resources, Support), next event.
2. **My Recovery**: sobriety tracker (date, days, since-date), milestones (30/60/90/6mo/1yr…, celebrated when hit), goals (add, check off).
3. **Daily Check-In**: mood (Great/Good/Okay/Struggling/I need support), cravings (None/Mild/Moderate/High), optional note, optional "I'd like a follow-up from my coordinator", submit. Confirmation screen with a short encouraging message; "I need support" and "High" cravings immediately show support options + 988.
4. **Alumni Events**: Upcoming / My Registrations; register in one tap; add to calendar.
5. **Resources**: filterable (Wellness, Relapse Prevention, Life Skills, Local Meetings), articles, local AA/NA meeting finder by zip.
6. **My Support**: "not monitored 24/7" notice with business hours and 988/911, Request Support, message my coordinator (named, with photo), message history.

**First-run flow** (once): welcome → confirm it's you → consent (communications and what staff can see) → confirm/enter sobriety date → pick reminder preference (text/email/none, time of day) → Home.

**Engagement design (anti-guilt):** milestone celebrations; "Welcome back" rather than streak-loss; a weekly gentle digest; coordinator's personal note appears on Home; check-in reminders at the alumnus's chosen time, max one/day, easy to pause.

## 6. Identity and personal-link design

1. **Invite**: staff (or a Flow) create an invite for an `Alumni__c`. System generates a 256-bit random token, stores only its hash, expiry 72 h, single use, linked to the alumni record.
2. **Delivery**: SMS through CTM (primary: 2,579 have phones) or email (1,020). Respect `SMS_Opt_Out__c` and `Preferred_Contact_Method__c`. Message text is neutral: "Your Intrepid Connect link: {url}". No treatment or recovery wording.
3. **Redeem**: link opens the site; Apex validates token, marks it used, issues a session (HttpOnly, Secure cookie; 30-day sliding expiry; stored hashed in a session record).
4. **New device / expired session**: request a new link or a 6-digit code texted to the number on file. A new link is only ever sent to the phone/email on file, never to a number typed into the site.
5. **Guardrails**: rate limits per IP and per record; lockout after repeated bad codes; coordinator can revoke all sessions; changing phone/email on the record revokes sessions; "Not me?" link on every message; every login/access written to `App_Audit_Event__c`.
6. **Optional PIN** for sensitive screens (messages, check-in history) on shared devices; v1 default on for messages.

## 7. Salesforce data model (proposed; builder to confirm names)

Reuse: `Alumni__c` (add `App_Status__c` [Not invited / Invited / Active / Lapsing / Inactive / Revoked], `Last_App_Login__c`, `App_Consent_Date__c`, `First_App_Login__c`), `Sobriety_Log__c`, `Alumni_Follow_Up_Record__c` (support requests), `App_Audit_Event__c`, `Alumni_Group__c`.

New: `Alumni_Invite__c` (token hash, channel, expiry, status), `Alumni_App_Session__c` (hash, device hint, last seen, revoked), `Alumni_Check_In__c` (mood, cravings, note, wants follow-up, timestamp), `Alumni_Goal__c`, `Alumni_Event__c` + `Alumni_Event_Registration__c`, `Alumni_Resource__c` (staff-managed content), `Alumni_Message__c` (thread with coordinator).

Roll-ups write back to `Alumni__c`: `Last_Checkin_Date__c`, mood trend, sobriety fields, `App_Status__c` (Active = check-in or login in last 7 days, Lapsing = 8–21, Inactive = 22+, tunable).

## 8. Staff experience in Salesforce

- **Alumni Coordinator console**: App Status, last login, last check-in, mood trend, open support request, unread messages on the `Alumni__c` page and list views (My Alumni — Struggling, Lapsing, Never invited, Invited not opened).
- **Automation (Flows)**: "Struggling"/"I need support"/High cravings → immediate high-priority Task + email/Slack alert to the coordinator (or on-call alumni staff if none, 2,487 of 3,111 have one). No check-in 7/14 days → Task for a personal touch. New message → notification.
- **Dashboards**: adoption funnel (invited → opened → first check-in → weekly active), check-ins per week, mood/cravings distribution, response time to support requests, coordinator workload.
- **Messaging**: replies from coordinators in Salesforce appear in the app; optional SMS nudge "You have a new message" with no content.

## 9. Security and compliance

Compliance review (HIPAA, 42 CFR Part 2, SMS consent/TCPA, BAA with Salesforce and CTM) **before pilot**. Minimum necessary data shown; encrypted at rest per org settings (confirm Shield/field encryption need); guest profile limited to the Apex entry points and nothing else; no PHI in SMS/email; audit log retained; penetration/guest-access review before launch; clear privacy notice and consent text in first-run flow.

## 10. Rollout

0. Compliance gate and data prep (phone/email cleanup, dedupe, opt-out check, coordinator assignment).
1. Build and internal test with staff.
2. **Pilot** with one coordinator's alumni (a few hundred, phone on file, SMS opted in) for 4–6 weeks.
3. Review adoption/engagement, adjust, expand to the rest in waves.

**My call (flagged):** pilot first, not all 3,111 at once. The original question about launch scope was left open; the design works either way.

## 11. Left to the builder / open items

- Exact object and field names, Apex structure, session/token implementation, LWR component breakdown.
- Content: initial resource articles, event list, milestone copy (needs staff input).
- SMS volume and CTM sending limits/cost; choice of reminder times.
- Whether to build into "Intrepid Alumni Hub" or a fresh site (my lean: reuse and retire the other stubs).
- Meeting finder data source (public AA/NA directories or a staff-curated list).
- Branding assets, domain (e.g. connect.intrepidrecovery.com).

## 12. Calls I made (please check)

Pilot-first rollout; 72 h single-use link, 30-day session; SMS-first delivery; PIN on messages by default; App Status thresholds (7/21 days); reuse `Alumni_Follow_Up_Record__c` for support requests; "Intrepid Connect" neutral name in all texts; no push notifications in v1.

## 13. Additions after builder review (my calls, marked)

- **Session carrier (my call):** put the site on a custom domain so the session cookie is same-site where Salesforce allows it. If that can't be done, fall back to a short-lived token in browser storage plus the PIN. Builder to confirm in the first technical spike before the Apex session layer is built.
- **Guest licence capacity (builder verifies):** confirm a new LWR site's guest user fits within the 25 guest licences (8 used), and check whether "Intrepid Alumni Hub" has guest config that conflicts. Also test load for a wave of a few hundred alumni opening links at once.
- **Existing fields (my call):** the app writes to new fields (`App_Last_Check_In__c`, `App_Status__c`, etc.) and only updates `Last_Checkin_Date__c` and the sobriety fields after the builder audits what already writes them (Flows, CTM sync, manual entry). Support requests go in a new record type on `Alumni_Follow_Up_Record__c` so existing coordinator reports are unaffected.
- **"Confirm it's you" (my call):** confirm date of birth (`Patient_DOB__c`) before the first session starts; separate rate limit and lockout; nothing shown until it passes.
- **Alumni with no phone/email (my call):** not invited by system. Coordinators generate a one-time link or QR code by hand. Invites go only to contact details marked verified by staff in the pilot; shared or doubtful numbers are excluded.
- **CTM sending (builder verifies):** outbound SMS from Salesforce, sending to numbers not in a conversation, and one-time-code delivery. If CTM can't do it, use a second SMS provider (new BAA and cost).
- **Pilot success (my proposal):** 60% of invited open the link; 40% check in at least once a week by week 4; every "I need support" gets a coordinator response within the target set in section 14.
- **MVP boundary (my call):** pilot includes Home, Check-In, My Recovery (tracker, milestones), Resources (staff-managed list), My Support/messaging, staff views and Flows. Events registration, goals and the meeting finder follow in the next wave.
