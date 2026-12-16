/**
 * Guest-facing entry points for the Intrepid Connect alumni app (Experience Cloud, guest user).
 *
 * The ONLY @AuraEnabled methods are redeemLink, confirmIdentity, completeFirstRun, getHome and
 * submitCheckIn. Staff-only service methods (AlumniTokenService.createInvite,
 * AlumniSessionService.revoke, AlumniSessionService.start with an arbitrary Id) are never exposed:
 * start() is called only with the Id that redeem() has just returned in the same transaction.
 * No method accepts an alumni Id from the client; every query and write is scoped to the alumni
 * Id resolved from a validated session token.
 *
 * Runs WITHOUT SHARING and uses explicit SYSTEM_MODE for SOQL/DML because the guest user has no
 * object or field access (same reasoning as the Task 2 services: at API 68 plain DML enforces FLS).
 *
 * Error handling (hard rule): no exception ever leaves an @AuraEnabled method, not even as
 * AuraHandledException. The services write failure audits, the invite Expired update and the
 * App_Verification_Needed__c flag before throwing AlumniAppException; if the exception escaped,
 * Salesforce would roll those writes back. Every failure returns one neutral result per method
 * (LINK_ERROR for redeemLink, SESSION_ERROR for the rest, false for the Boolean methods) so the
 * caller cannot tell which failure happened or whether an alumni record exists. Unexpected
 * exceptions roll back to the start of the call and write a CONTROLLER_ERROR audit instead.
 */
public without sharing class AlumniAppController {

    public static final String LINK_ERROR = 'LINK_INVALID';
    public static final String SESSION_ERROR = 'UNAVAILABLE';
    public static final String TIME_ZONE = 'America/Denver';
    public static final Integer NOTE_MAX = 2000;
    public static final String TASK_SUBJECT = 'Alumni app check-in needs follow-up';

    private static final List<String> MOOD_VALUES = new List<String>{ 'Great', 'Good', 'Okay', 'Struggling', 'Need support' };
    private static final List<String> CRAVING_VALUES = new List<String>{ 'None', 'Mild', 'Moderate', 'High' };
    private static final List<String> REMINDER_VALUES = new List<String>{ 'Text', 'Email', 'None' };
    private static final List<Integer> MILESTONES = new List<Integer>{ 30, 60, 90, 180, 270, 365 };

    // ---------- result types ----------

    public class SessionResult {
        @AuraEnabled public Boolean ok = false;
        @AuraEnabled public String sessionToken;
        @AuraEnabled public Boolean needsIdentity = false;
        @AuraEnabled public Boolean needsFirstRun = false;
        @AuraEnabled public String error = LINK_ERROR;
    }

    public class HomeData {
        @AuraEnabled public Boolean ok = false;
        @AuraEnabled public String error = SESSION_ERROR;
        @AuraEnabled public String firstName;
        @AuraEnabled public Integer daysSober;
        @AuraEnabled public Integer daysToNextMilestone;
        @AuraEnabled public String nextMilestoneLabel;
        @AuraEnabled public Boolean checkedInToday;
        @AuraEnabled public String coordinatorName;
        @AuraEnabled public Boolean needsFirstRun;
    }

    public class CheckInResult {
        @AuraEnabled public Boolean ok = false;
        @AuraEnabled public Boolean showSupport = false;
        @AuraEnabled public String error = SESSION_ERROR;
    }

    public class Milestone {
        public Integer daysTo;
        public String label;
        Milestone(Integer daysTo, String label) {
            this.daysTo = daysTo;
            this.label = label;
        }
    }

    // ---------- guest-callable surface ----------

    /** Redeems a personal link and starts an unverified session. */
    @AuraEnabled
    public static SessionResult redeemLink(String token) {
        SessionResult r = new SessionResult();
        Savepoint sp = Database.setSavepoint();
        try {
            Id alumniId = AlumniTokenService.redeem(token);
            String session = AlumniSessionService.start(alumniId);
            Alumni__c a = [SELECT App_Consent_Date__c FROM Alumni__c WHERE Id = :alumniId WITH SYSTEM_MODE LIMIT 1];
            r.ok = true;
            r.error = null;
            r.sessionToken = session;
            r.needsIdentity = true;
            r.needsFirstRun = a.App_Consent_Date__c == null;
        } catch (AlumniAppException e) {
            // Service already audited the failure; returning keeps that audit committed.
            return new SessionResult();
        } catch (Exception e) {
            unexpected(sp, 'redeemLink', e);
            return new SessionResult();
        }
        return r;
    }

    /** Confirms date of birth for the session. False for any failure (wrong, locked, no DOB, bad session). */
    @AuraEnabled
    public static Boolean confirmIdentity(String sessionToken, Date dob) {
        Savepoint sp = Database.setSavepoint();
        try {
            return AlumniSessionService.verifyIdentity(sessionToken, dob) == true;
        } catch (AlumniAppException e) {
            return false;
        } catch (Exception e) {
            unexpected(sp, 'confirmIdentity', e);
            return false;
        }
    }

    /**
     * Records first-run consent, the alumnus's own sobriety date (App_Sobriety_Date__c only; the
     * staff-owned Sobriety_Date__c is never written) and reminder preference (Text/Email/None,
     * blank = None). A blank sobriety date leaves any earlier app date as it is.
     */
    @AuraEnabled
    public static Boolean completeFirstRun(String sessionToken, Date sobrietyDate, Boolean consent, String reminderPref) {
        Savepoint sp = Database.setSavepoint();
        try {
            Id alumniId = AlumniSessionService.validate(sessionToken);
            if (consent != true) {
                reject(alumniId, 'FIRST_RUN_REJECTED', 'reason=noConsent');
            }
            Date today = denverToday();
            if (sobrietyDate != null && (sobrietyDate > today || sobrietyDate < today.addYears(-100))) {
                reject(alumniId, 'FIRST_RUN_REJECTED', 'reason=sobrietyDateOutOfRange');
            }
            String pref = String.isBlank(reminderPref) ? 'None' : canonical(reminderPref, REMINDER_VALUES);
            if (pref == null) {
                reject(alumniId, 'FIRST_RUN_REJECTED', 'reason=invalidReminderPreference');
            }
            Alumni__c upd = new Alumni__c(
                Id = alumniId,
                App_Consent_Date__c = System.now(),
                App_Reminder_Preference__c = pref
            );
            if (sobrietyDate != null) {
                upd.App_Sobriety_Date__c = sobrietyDate;
            }
            Database.update(upd, AccessLevel.SYSTEM_MODE);
            AlumniAuditService.log(alumniId, 'FIRST_RUN_COMPLETED',
                'reminder=' + pref + '; sobrietyDateGiven=' + (sobrietyDate != null));
            return true;
        } catch (AlumniAppException e) {
            return false;
        } catch (Exception e) {
            unexpected(sp, 'completeFirstRun', e);
            return false;
        }
    }

    /** Home screen data for the signed-in alumnus only. */
    @AuraEnabled
    public static HomeData getHome(String sessionToken) {
        Savepoint sp = Database.setSavepoint();
        try {
            Id alumniId = AlumniSessionService.validate(sessionToken);
            Alumni__c a = [
                SELECT Alumni_First_Name__c, App_Sobriety_Date__c, Sobriety_Date__c, App_Consent_Date__c,
                       Alumni_Coordinator__r.Name
                FROM Alumni__c WHERE Id = :alumniId WITH SYSTEM_MODE LIMIT 1
            ];
            Date today = denverToday();
            HomeData h = new HomeData();
            h.ok = true;
            h.error = null;
            h.firstName = a.Alumni_First_Name__c;
            h.coordinatorName = a.Alumni_Coordinator__r == null ? null : a.Alumni_Coordinator__r.Name;
            h.needsFirstRun = a.App_Consent_Date__c == null;
            Date start = a.App_Sobriety_Date__c != null ? a.App_Sobriety_Date__c : a.Sobriety_Date__c;
            if (start != null && start <= today) {
                h.daysSober = start.daysBetween(today);
                Milestone m = nextMilestone(h.daysSober);
                h.daysToNextMilestone = m.daysTo;
                h.nextMilestoneLabel = m.label;
            }
            String key = dayKey(alumniId, today);
            h.checkedInToday = [
                SELECT COUNT() FROM Alumni_Check_In__c
                WHERE Alumni_Day_Key__c = :key AND Alumni__c = :alumniId WITH SYSTEM_MODE
            ] > 0;
            return h;
        } catch (AlumniAppException e) {
            return new HomeData();
        } catch (Exception e) {
            unexpected(sp, 'getHome', e);
            return new HomeData();
        }
    }

    /**
     * Saves today's check-in (one per alumnus per America/Denver day; a second submit updates
     * it). Struggling / Need support / High cravings raise one High-priority Task per day for
     * the coordinator, or the record owner when there is no active coordinator. showSupport is
     * computed from the submitted answers, so crisis information is shown even if saving fails.
     */
    @AuraEnabled
    public static CheckInResult submitCheckIn(String sessionToken, String mood, String cravings, String note, Boolean wantsFollowUp) {
        String m = canonical(mood, MOOD_VALUES);
        String c = canonical(cravings, CRAVING_VALUES);
        Boolean concerning = m == 'Struggling' || m == 'Need support' || c == 'High';
        CheckInResult r = new CheckInResult();
        r.showSupport = concerning;
        Savepoint sp = Database.setSavepoint();
        try {
            Id alumniId = AlumniSessionService.validate(sessionToken);
            if (m == null || c == null) {
                reject(alumniId, 'CHECK_IN_REJECTED', 'reason=invalidMoodOrCravings');
            }
            // Lock the alumnus row so two devices submitting at once serialise on the day key.
            Alumni__c a = [
                SELECT Id, OwnerId, Alumni_Coordinator__c, First_App_Login__c
                FROM Alumni__c WHERE Id = :alumniId WITH SYSTEM_MODE LIMIT 1 FOR UPDATE
            ];
            Date today = denverToday();
            Datetime now = System.now();
            String key = dayKey(alumniId, today);
            String cleanNote = String.isBlank(note) ? null : note.left(NOTE_MAX);

            List<Alumni_Check_In__c> existing = [
                SELECT Id FROM Alumni_Check_In__c
                WHERE Alumni_Day_Key__c = :key AND Alumni__c = :alumniId WITH SYSTEM_MODE LIMIT 1
            ];
            Alumni_Check_In__c rec;
            if (existing.isEmpty()) {
                rec = new Alumni_Check_In__c(Alumni__c = alumniId, Alumni_Day_Key__c = key);
            } else {
                rec = new Alumni_Check_In__c(Id = existing[0].Id);
            }
            rec.Check_In_Date__c = today;
            rec.Mood__c = m;
            rec.Cravings__c = c;
            rec.Note__c = cleanNote;
            rec.Wants_Follow_Up__c = wantsFollowUp == true;
            if (rec.Id == null) {
                Database.insert(rec, AccessLevel.SYSTEM_MODE);
            } else {
                Database.update(rec, AccessLevel.SYSTEM_MODE);
            }

            Database.update(new Alumni__c(
                Id = alumniId,
                App_Last_Check_In__c = today,
                Last_Check_In_Mood__c = m,
                App_Status__c = 'Active',
                First_App_Login__c = a.First_App_Login__c == null ? now : a.First_App_Login__c,
                Last_App_Login__c = now
            ), AccessLevel.SYSTEM_MODE);

            String alert = concerning ? raiseAlert(a, today) : 'none';
            AlumniAuditService.log(alumniId, 'CHECK_IN',
                'checkIn=' + rec.Id + '; updated=' + !existing.isEmpty() + '; alert=' + alert);
            r.ok = true;
            r.error = null;
            return r;
        } catch (AlumniAppException e) {
            return r;
        } catch (Exception e) {
            unexpected(sp, 'submitCheckIn', e);
            return r;
        }
    }

    // ---------- helpers (not exposed to the client) ----------

    /** Creates the follow-up Task unless one is already open for today. Returns the audit outcome. */
    private static String raiseAlert(Alumni__c a, Date today) {
        Integer open = [
            SELECT COUNT() FROM Task
            WHERE WhatId = :a.Id AND Subject = :TASK_SUBJECT AND ActivityDate = :today AND IsClosed = false
            WITH SYSTEM_MODE
        ];
        if (open > 0) {
            return 'alreadyOpen';
        }
        Id ownerId = routeOwner(a);
        if (ownerId == null) {
            AlumniAuditService.log(a.Id, 'ALERT_UNROUTED', 'reason=noActiveCoordinatorOrOwner');
            return 'unrouted';
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Task t = new Task(
                OwnerId = ownerId,
                WhatId = a.Id,
                Subject = TASK_SUBJECT,
                Priority = 'High',
                ActivityDate = today
            );
            Database.insert(t, AccessLevel.SYSTEM_MODE);
            return 'task=' + t.Id;
        } catch (Exception e) {
            // Keep the check-in; record that the alert could not be created.
            Database.rollback(sp);
            AlumniAuditService.log(a.Id, 'ALERT_FAILED', 'type=' + e.getTypeName());
            return 'failed';
        }
    }

    /**
     * Alumni_Coordinator__c when set and active; otherwise the Alumni__c record owner (the
     * on-call fallback) when it is an active user; otherwise null.
     */
    private static Id routeOwner(Alumni__c a) {
        Set<Id> candidates = new Set<Id>();
        if (a.Alumni_Coordinator__c != null) {
            candidates.add(a.Alumni_Coordinator__c);
        }
        if (a.OwnerId != null && a.OwnerId.getSobjectType() == User.SObjectType) {
            candidates.add(a.OwnerId);
        }
        if (candidates.isEmpty()) {
            return null;
        }
        Map<Id, User> active = new Map<Id, User>([
            SELECT Id FROM User WHERE Id IN :candidates AND IsActive = true WITH SYSTEM_MODE
        ]);
        if (a.Alumni_Coordinator__c != null && active.containsKey(a.Alumni_Coordinator__c)) {
            return a.Alumni_Coordinator__c;
        }
        if (a.OwnerId != null && active.containsKey(a.OwnerId)) {
            return a.OwnerId;
        }
        return null;
    }

    /** Next milestone strictly after the given day count: 30/60/90/180/270/365 days, then every 365. */
    @TestVisible
    private static Milestone nextMilestone(Integer days) {
        Integer next;
        for (Integer m : MILESTONES) {
            if (m > days) {
                next = m;
                break;
            }
        }
        if (next == null) {
            next = (days / 365 + 1) * 365;
        }
        return new Milestone(next - days, milestoneLabel(next));
    }

    private static String milestoneLabel(Integer m) {
        if (m == 180) {
            return '6 months';
        }
        if (m == 270) {
            return '9 months';
        }
        if (m >= 365) {
            Integer years = m / 365;
            return years == 1 ? '1 year' : years + ' years';
        }
        return m + '-day';
    }

    /** Unique per alumnus per America/Denver day, e.g. a0X...AAA-20261216. */
    @TestVisible
    private static String dayKey(Id alumniId, Date d) {
        return String.valueOf(alumniId) + '-' + Datetime.newInstanceGmt(d, Time.newInstance(0, 0, 0, 0)).formatGmt('yyyyMMdd');
    }

    private static Date denverToday() {
        return Date.valueOf(System.now().format('yyyy-MM-dd', TIME_ZONE));
    }

    /** The allowed value matching the input (trimmed, case-insensitive), or null. */
    private static String canonical(String value, List<String> allowed) {
        if (String.isBlank(value)) {
            return null;
        }
        for (String v : allowed) {
            if (v.equalsIgnoreCase(value.trim())) {
                return v;
            }
        }
        return null;
    }

    /** Audits an input refusal and throws; the caller's catch turns it into the neutral result. */
    private static void reject(Id alumniId, String action, String detail) {
        AlumniAuditService.log(alumniId, action, detail);
        throw new AlumniAppException('INVALID_INPUT');
    }

    /** Unexpected error: undo the call's partial writes, then audit (type only, no message/PHI). */
    private static void unexpected(Savepoint sp, String method, Exception e) {
        try {
            Database.rollback(sp);
            AlumniAuditService.log(null, 'CONTROLLER_ERROR', 'method=' + method + '; type=' + e.getTypeName());
        } catch (Exception ignored) {
            // Nothing more can be done without throwing to the guest.
            System.debug(LoggingLevel.ERROR, 'AlumniAppController.' + method + ' failed: ' + e.getTypeName());
        }
    }
}
