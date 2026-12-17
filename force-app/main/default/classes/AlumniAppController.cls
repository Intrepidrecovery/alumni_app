/**
 * Guest-facing entry points for the Intrepid Connect alumni app (Experience Cloud, guest user).
 *
 * The ONLY @AuraEnabled methods (eleven) are redeemLink, confirmIdentity, completeFirstRun,
 * updateSobrietyDate, getHome, submitCheckIn, getRecovery, getEvents, getResources, getSupport and
 * requestCallback (GuestAccessTest checks this list). Staff-only service methods (AlumniTokenService.createInvite,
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
 * (LINK_ERROR for redeemLink; for the rest see the error codes below) so the
 * caller cannot tell which failure happened or whether an alumni record exists. Unexpected
 * exceptions roll back to the start of the call and write a CONTROLLER_ERROR audit instead.
 *
 * Error codes for the session-based methods: SESSION_INVALID only when the session token fails
 * validation (unknown, expired, revoked session, App_Status__c Revoked, or identity not yet
 * verified; all causes give the identical result), so the screens can say the link has expired.
 * UNAVAILABLE for anything else (unexpected or transient failure, refused input), so the screens
 * keep the session and offer a retry. confirmIdentity also returns NOT_CONFIRMED for a wrong,
 * locked or missing date of birth (same result for all three).
 *
 * Alumni_Event__c and Alumni_Resource__c are staff-managed content: the guest has no access to
 * them; getEvents/getResources read only Published records in system mode, after the same
 * session check as every other method, and return plain values (no record Ids).
 */
public without sharing class AlumniAppController {
  public static final String LINK_ERROR = 'LINK_INVALID';
  public static final String SESSION_ERROR = 'UNAVAILABLE';
  public static final String SESSION_INVALID = AlumniSessionService.SESSION_INVALID;
  public static final String NOT_CONFIRMED = 'NOT_CONFIRMED';
  public static final String TIME_ZONE = 'America/Denver';
  public static final Integer NOTE_MAX = 2000;
  public static final Integer STATS_WINDOW_DAYS = 30;
  public static final String TASK_SUBJECT = 'Alumni app check-in needs follow-up';

  private static final List<String> MOOD_VALUES = new List<String>{
    'Great',
    'Good',
    'Okay',
    'Struggling',
    'Need support'
  };
  private static final List<String> CRAVING_VALUES = new List<String>{
    'None',
    'Mild',
    'Moderate',
    'High'
  };
  private static final List<String> REMINDER_VALUES = new List<String>{
    'Text',
    'Email',
    'None'
  };
  private static final List<Integer> MILESTONES = new List<Integer>{
    30,
    60,
    90,
    180,
    270,
    365
  };

  public static final String FOLLOW_UP_SUBJECT = 'Alumni app follow-up requested';
  public static final String CALLBACK_SUBJECT = 'Alumni app call back requested';
  /** Open call-back Tasks allowed per alumnus per America/Denver day. */
  public static final Integer CALLBACK_DAILY_MAX = 3;
  /** Task.App_Callback_Note__c is a Text Area (255): activities do not allow long text. */
  public static final Integer CALLBACK_NOTE_MAX = 255;
  public static final String BUSINESS_HOURS = 'Mon–Fri, 8:00 AM–5:00 PM MT';
  public static final Integer EVENTS_LIMIT = 50;
  public static final Integer RESOURCES_LIMIT = 100;
  public static final Integer EVENT_DESCRIPTION_MAX = 2000;
  private static final List<String> CALLBACK_WHO_VALUES = new List<String>{
    'Coordinator',
    'Alumni team',
    'Admissions'
  };
  /** Business-hours slots only (no Evening: requests are handled Mon–Fri, 8 AM–5 PM MT). */
  private static final List<String> CALLBACK_TIME_VALUES = new List<String>{
    'Morning',
    'Afternoon'
  };
  /** requestCallback error when no Task could be created (nobody to route to, or the insert failed). */
  public static final String CALLBACK_NOT_SENT = 'NOT_SENT';
  /** Resources page section order (Urgent help first); unknown categories go last. */
  @TestVisible
  private static final List<String> RESOURCE_CATEGORIES = new List<String>{
    'Urgent help',
    'Community and meetings',
    'Daily life',
    'Other'
  };
  public static final String SETTING_RECORD = 'Default';

  // Test-only fault injection and configuration override (never set outside tests).
  @TestVisible
  private static Integer forcedTaskFailures = 0;
  @TestVisible
  private static Boolean forceUnexpectedError = false;
  @TestVisible
  private static Boolean forceStatsFailure = false;
  private static Boolean alertOwnerOverridden = false;
  private static String alertOwnerOverride;

  private static Boolean supportPhonesOverridden = false;
  private static String admissionsPhoneOverride;
  private static String alumniTeamPhoneOverride;

  @TestVisible
  private static void setSupportPhonesForTest(
    String admissionsPhone,
    String alumniTeamPhone
  ) {
    supportPhonesOverridden = true;
    admissionsPhoneOverride = admissionsPhone;
    alumniTeamPhoneOverride = alumniTeamPhone;
  }

  @TestVisible
  private static void setAlertOwnerForTest(Id ownerId) {
    alertOwnerOverridden = true;
    alertOwnerOverride = ownerId;
  }

  private class InjectedFaultException extends Exception {
  }

  // ---------- result types ----------

  public class SessionResult {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public String sessionToken;
    @AuraEnabled
    public Boolean needsIdentity = false;
    @AuraEnabled
    public Boolean needsFirstRun = false;
    @AuraEnabled
    public String error = LINK_ERROR;
  }

  public class HomeData {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public String error = SESSION_ERROR;
    @AuraEnabled
    public String firstName;
    @AuraEnabled
    public Integer daysSober;
    @AuraEnabled
    public Integer daysToNextMilestone;
    @AuraEnabled
    public String nextMilestoneLabel;
    @AuraEnabled
    public Boolean checkedInToday;
    @AuraEnabled
    public String coordinatorName;
    @AuraEnabled
    public Boolean needsFirstRun;
    /** Null when the stats could not be read; Home still loads. */
    @AuraEnabled
    public CheckInStats stats;
    /**
     * Today's "Just for today" reading (Alumni_Daily_Reading__mdt, see dailyReading). All three
     * are null when there is no active reading or it could not be read; the card is then left out.
     */
    @AuraEnabled
    public String readingTitle;
    @AuraEnabled
    public String readingBody;
    /** The America/Denver date the reading is for; the screen formats it. */
    @AuraEnabled
    public Date readingDate;
  }

  /**
   * Check-in KPI for the signed-in alumnus: aggregate counts only (no mood, note or other answers).
   * completedLast30 = days with a check-in among the last WINDOW_DAYS America/Denver days
   * (today and the 29 before it). streakDays = consecutive days with a check-in ending today, or
   * ending yesterday when there is none yet today; it is read from the same window, so it is
   * at most WINDOW_DAYS.
   */
  public class CheckInStats {
    @AuraEnabled
    public Integer completedLast30 = 0;
    @AuraEnabled
    public Integer windowDays = STATS_WINDOW_DAYS;
    @AuraEnabled
    public Integer streakDays = 0;
  }

  /** Result of confirmIdentity, completeFirstRun and updateSobrietyDate. */
  public class ActionResult {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public String error = SESSION_ERROR;
  }

  public class CheckInResult {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public Boolean showSupport = false;
    @AuraEnabled
    public String error = SESSION_ERROR;
    /** Set only on ok:true; null when the stats could not be read (the check-in still counts). */
    @AuraEnabled
    public CheckInStats stats;
    /** Set only on ok:true and only when the alumnus has a sobriety date (same values as Home). */
    @AuraEnabled
    public Integer daysSober;
    @AuraEnabled
    public Integer daysToNextMilestone;
    @AuraEnabled
    public String nextMilestoneLabel;
  }

  /** One milestone on the Recovery page. */
  public class MilestoneItem {
    @AuraEnabled
    public String label;
    @AuraEnabled
    public Integer days;
    @AuraEnabled
    public Boolean reached = false;
    /** Days until it is reached; 0 once reached. */
    @AuraEnabled
    public Integer daysAway;
  }

  /** One America/Denver day of the last-30-days grid: the date and whether there was a check-in. */
  public class CheckInDay {
    @AuraEnabled
    public Date day;
    @AuraEnabled
    public Boolean checkedIn = false;
  }

  /**
   * Recovery page. daysSober, sobrietyDate and the next-milestone fields are null when the alumnus
   * has no (past) sobriety date; milestones is then empty. checkInDays always holds the last
   * STATS_WINDOW_DAYS Denver days, oldest first (dates only: never mood, cravings or notes).
   */
  public class RecoveryData {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public String error = SESSION_ERROR;
    @AuraEnabled
    public Integer daysSober;
    @AuraEnabled
    public Date sobrietyDate;
    @AuraEnabled
    public Integer daysToNextMilestone;
    @AuraEnabled
    public String nextMilestoneLabel;
    @AuraEnabled
    public List<MilestoneItem> milestones;
    @AuraEnabled
    public List<CheckInDay> checkInDays;
  }

  /** A published event (plain text; link only when it is https). key is a list key, not an Id. */
  public class EventItem {
    @AuraEnabled
    public String key;
    @AuraEnabled
    public String title;
    @AuraEnabled
    public Datetime startAt;
    @AuraEnabled
    public Datetime endAt;
    @AuraEnabled
    public String location;
    @AuraEnabled
    public String category;
    @AuraEnabled
    public String description;
    @AuraEnabled
    public String link;
  }

  public class EventsData {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public String error = SESSION_ERROR;
    @AuraEnabled
    public List<EventItem> events;
  }

  /** A published resource. url only when https; phone as entered (the screen builds tel:). */
  public class ResourceItem {
    @AuraEnabled
    public String key;
    @AuraEnabled
    public String title;
    @AuraEnabled
    public String description;
    @AuraEnabled
    public String category;
    @AuraEnabled
    public String url;
    @AuraEnabled
    public String phone;
  }

  public class ResourcesData {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public String error = SESSION_ERROR;
    @AuraEnabled
    public List<ResourceItem> resources;
  }

  /** Support page: the alumnus's own coordinator (name; work phone of an active coordinator). */
  public class SupportData {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public String error = SESSION_ERROR;
    @AuraEnabled
    public String coordinatorName;
    @AuraEnabled
    public String coordinatorPhone;
    @AuraEnabled
    public String businessHours;
    /** Public admissions direct line (Alumni_App_Setting Default); null when not set. */
    @AuraEnabled
    public String admissionsPhone;
    /** Public alumni team line (Alumni_App_Setting Default); null when not set. */
    @AuraEnabled
    public String alumniTeamPhone;
  }

  /**
   * requestCallback result. alreadyRequested is true (with ok true) when the limit of call-back
   * requests due today and still open is reached: nothing new was created, the earlier requests
   * stand. ok is true only when a Task exists for the request; error CALLBACK_NOT_SENT means no
   * Task could be created (staff are alerted through the record flag).
   */
  public class CallbackResult {
    @AuraEnabled
    public Boolean ok = false;
    @AuraEnabled
    public String error = SESSION_ERROR;
    @AuraEnabled
    public Boolean alreadyRequested = false;
  }

  public class Milestone {
    public Integer daysTo;
    public String label;
    Milestone(Integer daysTo, String label) {
      this.daysTo = daysTo;
      this.label = label;
    }
  }

  /** Days in recovery and the next milestone; built by recoveryFor, shared by Home and check-in. */
  @TestVisible
  private class Recovery {
    public Integer daysSober;
    public Integer daysToNextMilestone;
    public String nextMilestoneLabel;
  }

  /** Base date for the daily reading rotation (index = days since this date, America/Denver). */
  @TestVisible
  private static final Date READING_EPOCH = Date.newInstance(2020, 1, 1);
  /** Test-only replacement for the deployed readings (never set outside tests). */
  @TestVisible
  private static List<Alumni_Daily_Reading__mdt> readingsForTest;

  // ---------- guest-callable surface ----------

  /** Redeems a personal link and starts an unverified session. */
  @AuraEnabled
  public static SessionResult redeemLink(String token) {
    SessionResult r = new SessionResult();
    Savepoint sp = Database.setSavepoint();
    try {
      Id alumniId = AlumniTokenService.redeem(token);
      String session = AlumniSessionService.start(alumniId);
      Alumni__c a = [
        SELECT App_Consent_Date__c
        FROM Alumni__c
        WHERE Id = :alumniId
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      r.ok = true;
      r.error = null;
      r.sessionToken = session;
      r.needsIdentity = true;
      r.needsFirstRun = a.App_Consent_Date__c == null;
    } catch (AlumniAppException e) {
      // Service already audited the failure; returning keeps that audit committed.
      return new SessionResult();
    } catch (Exception e) {
      unexpected(sp, 'redeemLink', e, null);
      return new SessionResult();
    }
    return r;
  }

  /**
   * Confirms date of birth for the session. ok=false with NOT_CONFIRMED for a wrong, locked or
   * missing date of birth (identical for all three), SESSION_INVALID for a session that is no
   * longer live, UNAVAILABLE for an unexpected failure.
   */
  @AuraEnabled
  public static ActionResult confirmIdentity(String sessionToken, Date dob) {
    ActionResult r = new ActionResult();
    Savepoint sp = Database.setSavepoint();
    try {
      if (AlumniSessionService.verifyIdentity(sessionToken, dob) == true) {
        r.ok = true;
        r.error = null;
      } else {
        r.error = NOT_CONFIRMED;
      }
    } catch (AlumniAppException e) {
      r.error = errorFor(e);
    } catch (Exception e) {
      unexpected(sp, 'confirmIdentity', e, null);
    }
    return r;
  }

  /**
   * Records first-run consent, the alumnus's own sobriety date (App_Sobriety_Date__c only; the
   * staff-owned Sobriety_Date__c is never written) and reminder preference (Text/Email/None,
   * blank = None). A blank sobriety date leaves any earlier app date as it is.
   */
  @AuraEnabled
  public static ActionResult completeFirstRun(
    String sessionToken,
    Date sobrietyDate,
    Boolean consent,
    String reminderPref
  ) {
    ActionResult r = new ActionResult();
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      if (consent != true) {
        reject(alumniId, 'FIRST_RUN_REJECTED', 'reason=noConsent');
      }
      Date today = denverToday();
      if (
        sobrietyDate != null &&
        (sobrietyDate > today ||
        sobrietyDate < today.addYears(-100))
      ) {
        reject(alumniId, 'FIRST_RUN_REJECTED', 'reason=sobrietyDateOutOfRange');
      }
      String pref = String.isBlank(reminderPref)
        ? 'None'
        : canonical(reminderPref, REMINDER_VALUES);
      if (pref == null) {
        reject(
          alumniId,
          'FIRST_RUN_REJECTED',
          'reason=invalidReminderPreference'
        );
      }
      Alumni__c cur = [
        SELECT App_Consent_Date__c, SMS_Opt_Out__c
        FROM Alumni__c
        WHERE Id = :alumniId
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      if (pref == 'Text' && cur.SMS_Opt_Out__c) {
        // Never schedule text reminders for someone who opted out of SMS.
        pref = 'None';
      }
      Alumni__c upd = new Alumni__c(
        Id = alumniId,
        // Keep the original consent timestamp on repeat calls.
        App_Consent_Date__c = cur.App_Consent_Date__c == null
          ? System.now()
          : cur.App_Consent_Date__c,
        App_Reminder_Preference__c = pref
      );
      if (sobrietyDate != null) {
        upd.App_Sobriety_Date__c = sobrietyDate;
      }
      Database.update(upd, AccessLevel.SYSTEM_MODE);
      AlumniAuditService.log(
        alumniId,
        'FIRST_RUN_COMPLETED',
        'reminder=' + pref + '; sobrietyDateGiven=' + (sobrietyDate != null)
      );
      r.ok = true;
      r.error = null;
    } catch (AlumniAppException e) {
      r.error = errorFor(e);
    } catch (Exception e) {
      unexpected(sp, 'completeFirstRun', e, alumniId);
    }
    return r;
  }

  /**
   * Date-only update from Home ("add your sobriety date"). Writes App_Sobriety_Date__c only:
   * never the staff-owned Sobriety_Date__c, the reminder preference or the consent date.
   * Requires an identity-verified session. Errors as for completeFirstRun.
   */
  @AuraEnabled
  public static ActionResult updateSobrietyDate(
    String sessionToken,
    Date sobrietyDate
  ) {
    ActionResult r = new ActionResult();
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      Date today = denverToday();
      if (sobrietyDate == null) {
        reject(alumniId, 'SOBRIETY_DATE_REJECTED', 'reason=missingDate');
      }
      if (sobrietyDate > today || sobrietyDate < today.addYears(-100)) {
        reject(
          alumniId,
          'SOBRIETY_DATE_REJECTED',
          'reason=sobrietyDateOutOfRange'
        );
      }
      Database.update(
        new Alumni__c(Id = alumniId, App_Sobriety_Date__c = sobrietyDate),
        AccessLevel.SYSTEM_MODE
      );
      AlumniAuditService.log(
        alumniId,
        'SOBRIETY_DATE_UPDATED',
        'sobrietyDateGiven=true'
      );
      r.ok = true;
      r.error = null;
    } catch (AlumniAppException e) {
      r.error = errorFor(e);
    } catch (Exception e) {
      unexpected(sp, 'updateSobrietyDate', e, alumniId);
    }
    return r;
  }

  /** Home screen data for the signed-in alumnus only. */
  @AuraEnabled
  public static HomeData getHome(String sessionToken) {
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      faultPoint();
      Alumni__c a = [
        SELECT
          Alumni_First_Name__c,
          App_Sobriety_Date__c,
          Sobriety_Date__c,
          App_Consent_Date__c,
          Alumni_Coordinator__r.Name
        FROM Alumni__c
        WHERE Id = :alumniId
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      Date today = denverToday();
      HomeData h = new HomeData();
      h.ok = true;
      h.error = null;
      h.firstName = a.Alumni_First_Name__c;
      h.coordinatorName = a.Alumni_Coordinator__r == null
        ? null
        : a.Alumni_Coordinator__r.Name;
      h.needsFirstRun = a.App_Consent_Date__c == null;
      Recovery rec = recoveryFor(a, today);
      if (rec != null) {
        h.daysSober = rec.daysSober;
        h.daysToNextMilestone = rec.daysToNextMilestone;
        h.nextMilestoneLabel = rec.nextMilestoneLabel;
      }
      String key = dayKey(alumniId, today);
      h.checkedInToday =
        [
          SELECT COUNT()
          FROM Alumni_Check_In__c
          WHERE Alumni_Day_Key__c = :key AND Alumni__c = :alumniId
          WITH SYSTEM_MODE
        ] > 0;
      h.stats = checkInStats(alumniId, today);
      Alumni_Daily_Reading__mdt reading = safeDailyReading(today);
      if (reading != null) {
        h.readingTitle = reading.Title__c;
        h.readingBody = reading.Body__c;
        h.readingDate = today;
      }
      return h;
    } catch (AlumniAppException e) {
      HomeData failed = new HomeData();
      failed.error = errorFor(e);
      return failed;
    } catch (Exception e) {
      unexpected(sp, 'getHome', e, alumniId);
      return new HomeData();
    }
  }

  /**
   * Saves today's check-in (one per alumnus per America/Denver day). A second submit the same
   * day updates that record without erasing what was reported earlier: the more severe mood and
   * cravings of the day are kept, a new note is appended to the earlier one (2,000 characters in
   * all), and a follow-up request stays set once made. Last_Check_In_Mood__c follows the kept
   * mood. Alerts are decided from the answers just submitted (deduped per day). Struggling / Need support / High cravings raise one High-priority Task per day; a
   * follow-up request on a calm day raises one Normal-priority Task per day. Routing: active
   * coordinator, then active record owner, then Alumni_App_Setting__mdt.Default.Alert_Owner_Id__c;
   * if nobody can take it, Alumni__c.App_Alert_Unrouted__c is set for staff. showSupport is
   * computed from the submitted answers, so crisis information is shown even if saving fails.
   */
  @AuraEnabled
  public static CheckInResult submitCheckIn(
    String sessionToken,
    String mood,
    String cravings,
    String note,
    Boolean wantsFollowUp
  ) {
    String m = canonical(mood, MOOD_VALUES);
    String c = canonical(cravings, CRAVING_VALUES);
    Boolean concerning =
      m == 'Struggling' ||
      m == 'Need support' ||
      c == 'High';
    CheckInResult r = new CheckInResult();
    r.showSupport = concerning;
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      if (m == null || c == null) {
        reject(alumniId, 'CHECK_IN_REJECTED', 'reason=invalidMoodOrCravings');
      }
      // Lock the alumnus row so two devices submitting at once serialise on the day key.
      Alumni__c a = [
        SELECT
          Id,
          OwnerId,
          Alumni_Coordinator__c,
          First_App_Login__c,
          App_Status__c,
          App_Sobriety_Date__c,
          Sobriety_Date__c
        FROM Alumni__c
        WHERE Id = :alumniId
        WITH SYSTEM_MODE
        LIMIT 1
        FOR UPDATE
      ];
      Date today = denverToday();
      Datetime now = System.now();
      String key = dayKey(alumniId, today);
      String cleanNote = String.isBlank(note) ? null : note.left(NOTE_MAX);

      List<Alumni_Check_In__c> existing = [
        SELECT Id, Mood__c, Cravings__c, Note__c, Wants_Follow_Up__c
        FROM Alumni_Check_In__c
        WHERE Alumni_Day_Key__c = :key AND Alumni__c = :alumniId
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      Alumni_Check_In__c rec;
      if (existing.isEmpty()) {
        rec = new Alumni_Check_In__c(
          Alumni__c = alumniId,
          Alumni_Day_Key__c = key,
          Mood__c = m,
          Cravings__c = c,
          Note__c = cleanNote,
          Wants_Follow_Up__c = wantsFollowUp == true
        );
      } else {
        Alumni_Check_In__c prev = existing[0];
        rec = new Alumni_Check_In__c(
          Id = prev.Id,
          Mood__c = moreSevere(prev.Mood__c, m, MOOD_VALUES),
          Cravings__c = moreSevere(prev.Cravings__c, c, CRAVING_VALUES),
          Note__c = appendNote(prev.Note__c, cleanNote, now),
          Wants_Follow_Up__c = prev.Wants_Follow_Up__c == true ||
            wantsFollowUp == true
        );
      }
      rec.Check_In_Date__c = today;
      if (rec.Id == null) {
        Database.insert(rec, AccessLevel.SYSTEM_MODE);
      } else {
        Database.update(rec, AccessLevel.SYSTEM_MODE);
      }

      Alumni__c upd = new Alumni__c(
        Id = alumniId,
        App_Last_Check_In__c = today,
        Last_Check_In_Mood__c = rec.Mood__c,
        First_App_Login__c = a.First_App_Login__c == null
          ? now
          : a.First_App_Login__c,
        Last_App_Login__c = now
      );
      if (a.App_Status__c != AlumniSessionService.STATUS_REVOKED) {
        // Never overwrite a staff-set Revoked (validate() already refuses; second guard).
        upd.App_Status__c = 'Active';
      }
      Database.update(upd, AccessLevel.SYSTEM_MODE);

      faultPoint();
      String alert = 'none';
      if (concerning) {
        alert = raiseAlert(a, today, TASK_SUBJECT, 'High');
      } else if (wantsFollowUp == true) {
        alert = raiseAlert(a, today, FOLLOW_UP_SUBJECT, 'Normal');
      }
      AlumniAuditService.log(
        alumniId,
        'CHECK_IN',
        'checkIn=' +
          rec.Id +
          '; updated=' +
          !existing.isEmpty() +
          '; alert=' +
          alert
      );
      r.ok = true;
      r.error = null;
      // Read after the save, alert and audit: never part of the safety path.
      r.stats = checkInStats(alumniId, today);
      Recovery recovery = recoveryFor(a, today);
      if (recovery != null) {
        r.daysSober = recovery.daysSober;
        r.daysToNextMilestone = recovery.daysToNextMilestone;
        r.nextMilestoneLabel = recovery.nextMilestoneLabel;
      }
      return r;
    } catch (AlumniAppException e) {
      r.error = errorFor(e);
      return r;
    } catch (Exception e) {
      unexpected(sp, 'submitCheckIn', e, alumniId);
      if (concerning && alumniId != null) {
        // The rollback removed the check-in and any Task: make the concerning answers visible
        // to staff on the token-resolved record (best effort, never throws to the guest).
        try {
          flagUnrouted(alumniId);
          AlumniAuditService.log(
            alumniId,
            'ALERT_UNROUTED',
            'priority=High; reason=controllerError'
          );
        } catch (Exception ignored) {
          System.debug(
            LoggingLevel.ERROR,
            'AlumniAppController.submitCheckIn flag failed: ' +
            ignored.getTypeName()
          );
        }
      }
      return r;
    }
  }

  /**
   * Recovery page for the signed-in alumnus only: days in recovery from their own record's
   * sobriety date (App_Sobriety_Date__c, else the staff Sobriety_Date__c, exactly as on Home), the
   * fixed milestones (30/60/90 days, 6 months, 1 year) and which of the last 30 America/Denver
   * days have a check-in. Dates only: never mood, cravings, notes or follow-up answers.
   */
  @AuraEnabled
  public static RecoveryData getRecovery(String sessionToken) {
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      faultPoint();
      Alumni__c a = [
        SELECT App_Sobriety_Date__c, Sobriety_Date__c
        FROM Alumni__c
        WHERE Id = :alumniId
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      Date today = denverToday();
      RecoveryData d = new RecoveryData();
      d.milestones = new List<MilestoneItem>();
      Recovery rec = recoveryFor(a, today);
      if (rec != null) {
        d.daysSober = rec.daysSober;
        d.sobrietyDate = today.addDays(-rec.daysSober);
        d.daysToNextMilestone = rec.daysToNextMilestone;
        d.nextMilestoneLabel = rec.nextMilestoneLabel;
        d.milestones = recoveryMilestones(rec.daysSober);
      }
      d.checkInDays = new List<CheckInDay>();
      Set<Date> done = checkInDates(alumniId, today);
      for (Integer i = STATS_WINDOW_DAYS - 1; i >= 0; i--) {
        CheckInDay day = new CheckInDay();
        day.day = today.addDays(-i);
        day.checkedIn = done.contains(day.day);
        d.checkInDays.add(day);
      }
      d.ok = true;
      d.error = null;
      return d;
    } catch (AlumniAppException e) {
      RecoveryData failed = new RecoveryData();
      failed.error = errorFor(e);
      return failed;
    } catch (Exception e) {
      unexpected(sp, 'getRecovery', e, alumniId);
      return new RecoveryData();
    }
  }

  /**
   * Published events that have not ended yet, soonest first, at most EVENTS_LIMIT: an event with
   * an end time is kept until it ends (so one in progress still shows); one without an end time
   * is kept for the whole America/Denver day it starts on. Plain text only; the description is capped at 2,000 characters and the link is
   * returned only when it starts with https://. No record Ids leave the server.
   */
  @AuraEnabled
  public static EventsData getEvents(String sessionToken) {
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      faultPoint();
      Datetime startFrom = denverStartOfDay(denverToday());
      Datetime now = System.now();
      EventsData d = new EventsData();
      d.events = new List<EventItem>();
      for (Alumni_Event__c e : [
        SELECT
          Title__c,
          Start__c,
          End__c,
          Location__c,
          Category__c,
          Description__c,
          Link__c
        FROM Alumni_Event__c
        WHERE
          Published__c = TRUE
          AND (End__c >= :now
          OR (End__c = NULL
          AND Start__c >= :startFrom))
        WITH SYSTEM_MODE
        ORDER BY Start__c ASC, Title__c ASC
        LIMIT :EVENTS_LIMIT
      ]) {
        EventItem item = new EventItem();
        item.key = 'event-' + d.events.size();
        item.title = e.Title__c;
        item.startAt = e.Start__c;
        item.endAt = e.End__c;
        item.location = blankToNull(e.Location__c);
        item.category = blankToNull(e.Category__c);
        item.description = String.isBlank(e.Description__c)
          ? null
          : e.Description__c.left(EVENT_DESCRIPTION_MAX);
        item.link = httpsOnly(e.Link__c);
        d.events.add(item);
      }
      d.ok = true;
      d.error = null;
      return d;
    } catch (AlumniAppException e) {
      EventsData failed = new EventsData();
      failed.error = errorFor(e);
      return failed;
    } catch (Exception e) {
      unexpected(sp, 'getEvents', e, alumniId);
      return new EventsData();
    }
  }

  /**
   * Published resources, at most RESOURCES_LIMIT, grouped in the fixed category order (Urgent
   * help first; blank or unknown categories count as Other), then Sort_Order__c (blank last),
   * then title. The limit applies after the category order, so Urgent help is never cut. url only when it starts with https://. No record Ids leave the server.
   */
  @AuraEnabled
  public static ResourcesData getResources(String sessionToken) {
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      faultPoint();
      Map<String, List<ResourceItem>> byCategory = new Map<String, List<ResourceItem>>();
      for (String c : RESOURCE_CATEGORIES) {
        byCategory.put(c, new List<ResourceItem>());
      }
      // One query per category in page order, so the limit can never cut Urgent help in favour
      // of a later section; the last query takes blank and unknown categories (Other).
      List<String> known = new List<String>(RESOURCE_CATEGORIES);
      known.remove(known.indexOf('Other'));
      List<Alumni_Resource__c> rows = new List<Alumni_Resource__c>();
      for (String c : RESOURCE_CATEGORIES) {
        Integer room = RESOURCES_LIMIT - rows.size();
        if (room <= 0) {
          break;
        }
        if (c == 'Other') {
          rows.addAll(
            [
              SELECT Title__c, Description__c, Category__c, Url__c, Phone__c
              FROM Alumni_Resource__c
              WHERE
                Published__c = TRUE
                AND (Category__c = NULL
                OR Category__c NOT IN :known)
              WITH SYSTEM_MODE
              ORDER BY Sort_Order__c ASC NULLS LAST, Title__c ASC
              LIMIT :room
            ]
          );
        } else {
          rows.addAll(
            [
              SELECT Title__c, Description__c, Category__c, Url__c, Phone__c
              FROM Alumni_Resource__c
              WHERE Published__c = TRUE AND Category__c = :c
              WITH SYSTEM_MODE
              ORDER BY Sort_Order__c ASC NULLS LAST, Title__c ASC
              LIMIT :room
            ]
          );
        }
      }
      for (Alumni_Resource__c res : rows) {
        ResourceItem item = new ResourceItem();
        item.title = res.Title__c;
        item.description = blankToNull(res.Description__c);
        item.category = byCategory.containsKey(res.Category__c)
          ? res.Category__c
          : 'Other';
        item.url = httpsOnly(res.Url__c);
        item.phone = blankToNull(res.Phone__c);
        byCategory.get(item.category).add(item);
      }
      ResourcesData d = new ResourcesData();
      d.resources = new List<ResourceItem>();
      for (String c : RESOURCE_CATEGORIES) {
        for (ResourceItem item : byCategory.get(c)) {
          item.key = 'resource-' + d.resources.size();
          d.resources.add(item);
        }
      }
      d.ok = true;
      d.error = null;
      return d;
    } catch (AlumniAppException e) {
      ResourcesData failed = new ResourcesData();
      failed.error = errorFor(e);
      return failed;
    } catch (Exception e) {
      unexpected(sp, 'getResources', e, alumniId);
      return new ResourcesData();
    }
  }

  /**
   * Support page: the alumnus's own coordinator name (as on Home) and, when the coordinator is an
   * active user with a work phone, that phone; plus the public admissions and alumni team lines
   * from Alumni_App_Setting__mdt Default (null when blank). Staff and business contact details
   * only; nothing about the alumnus is returned.
   */
  @AuraEnabled
  public static SupportData getSupport(String sessionToken) {
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      faultPoint();
      Alumni__c a = [
        SELECT
          Alumni_Coordinator__r.Name,
          Alumni_Coordinator__r.Phone,
          Alumni_Coordinator__r.IsActive
        FROM Alumni__c
        WHERE Id = :alumniId
        WITH SYSTEM_MODE
        LIMIT 1
      ];
      SupportData d = new SupportData();
      d.businessHours = BUSINESS_HOURS;
      if (supportPhonesOverridden && Test.isRunningTest()) {
        d.admissionsPhone = blankToNull(admissionsPhoneOverride);
        d.alumniTeamPhone = blankToNull(alumniTeamPhoneOverride);
      } else {
        Alumni_App_Setting__mdt setting = Alumni_App_Setting__mdt.getInstance(
          SETTING_RECORD
        );
        if (setting != null) {
          d.admissionsPhone = blankToNull(setting.Admissions_Phone__c);
          d.alumniTeamPhone = blankToNull(setting.Alumni_Team_Phone__c);
        }
      }
      User coordinator = a.Alumni_Coordinator__r;
      if (coordinator != null) {
        d.coordinatorName = coordinator.Name;
        if (coordinator.IsActive == true) {
          d.coordinatorPhone = blankToNull(coordinator.Phone);
        }
      }
      d.ok = true;
      d.error = null;
      return d;
    } catch (AlumniAppException e) {
      SupportData failed = new SupportData();
      failed.error = errorFor(e);
      return failed;
    } catch (Exception e) {
      unexpected(sp, 'getSupport', e, alumniId);
      return new SupportData();
    }
  }

  /**
   * Asks for a call back. who: Coordinator | Alumni team | Admissions; bestTime: Morning |
   * Afternoon (anything else is refused: UNAVAILABLE). note is optional alumnus-written plain
   * text, cut at 255 characters; it goes ONLY into Task.App_Callback_Note__c (not the
   * Description, which the assignment email may include), never into the subject, audit rows or
   * logs. Creates one Normal-priority Task, subject CALLBACK_SUBJECT, due today (Denver), with a
   * neutral Description ("Call back requested: <who>, best time <time>"), routed exactly like the
   * check-in alerts (active coordinator, then active record owner, then
   * Alumni_App_Setting__mdt.Default.Alert_Owner_Id__c). Admissions and Alumni team requests go
   * through the same chain. At most CALLBACK_DAILY_MAX call-back Tasks due today and still open
   * per alumnus: past that nothing is created and the result is ok with alreadyRequested = true.
   * When no Task can be created (nobody to route to, or the insert failed), the record is
   * flagged App_Alert_Unrouted__c and audited, and the result is ok = false with error
   * CALLBACK_NOT_SENT so the screen never says the request was sent. These misses create nothing
   * that counts toward the daily limit (still needs a valid session for each attempt).
   */
  @AuraEnabled
  public static CallbackResult requestCallback(
    String sessionToken,
    String who,
    String bestTime,
    String note
  ) {
    CallbackResult r = new CallbackResult();
    Id alumniId;
    Savepoint sp = Database.setSavepoint();
    try {
      alumniId = AlumniSessionService.validate(sessionToken);
      String w = canonical(who, CALLBACK_WHO_VALUES);
      String t = canonical(bestTime, CALLBACK_TIME_VALUES);
      if (w == null || t == null) {
        reject(alumniId, 'CALLBACK_REJECTED', 'reason=invalidChoice');
      }
      // Lock the alumnus row so two quick submits serialise on the daily count.
      Alumni__c a = [
        SELECT Id, OwnerId, Alumni_Coordinator__c
        FROM Alumni__c
        WHERE Id = :alumniId
        WITH SYSTEM_MODE
        LIMIT 1
        FOR UPDATE
      ];
      Date today = denverToday();
      String cleanNote = String.isBlank(note)
        ? null
        : note.left(CALLBACK_NOTE_MAX);
      String description =
        'Call back requested: ' +
        w +
        ', best time ' +
        t.toLowerCase();
      String alert = raiseAlert(
        a,
        today,
        CALLBACK_SUBJECT,
        'Normal',
        description,
        cleanNote,
        CALLBACK_DAILY_MAX
      );
      faultPoint();
      String choice = 'who=' + w + '; bestTime=' + t;
      if (alert == 'alreadyOpen') {
        AlumniAuditService.log(alumniId, 'CALLBACK_LIMITED', choice);
        r.alreadyRequested = true;
      } else {
        AlumniAuditService.log(
          alumniId,
          'CALLBACK_REQUESTED',
          choice + '; noteGiven=' + (cleanNote != null) + '; alert=' + alert
        );
        if (alert == 'unrouted' || alert == 'failed') {
          // Flag and audits stay (no rollback); the alumnus is told nothing was sent.
          r.error = CALLBACK_NOT_SENT;
          return r;
        }
      }
      r.ok = true;
      r.error = null;
    } catch (AlumniAppException e) {
      r.error = errorFor(e);
    } catch (Exception e) {
      unexpected(sp, 'requestCallback', e, alumniId);
    }
    return r;
  }

  /**
   * The more severe of two picklist values; severity follows list order (later = more severe:
   * Great < Good < Okay < Struggling < Need support; None < Mild < Moderate < High).
   */
  @TestVisible
  private static String moreSevere(
    String earlier,
    String later,
    List<String> ordered
  ) {
    return ordered.indexOf(earlier) > ordered.indexOf(later) ? earlier : later;
  }

  /**
   * Earlier note, then a newline and a time label, then the new note (plain text, capped at
   * NOTE_MAX; the earlier text is kept whole). A repeat of the same note is not appended twice.
   */
  @TestVisible
  private static String appendNote(String earlier, String added, Datetime at) {
    if (String.isBlank(added)) {
      return earlier;
    }
    if (String.isBlank(earlier)) {
      return added.left(NOTE_MAX);
    }
    if (earlier.endsWith(added)) {
      return earlier;
    }
    String label = '\nUpdate ' + at.format('h:mm a', TIME_ZONE) + ' MT: ';
    return (earlier + label + added).left(NOTE_MAX);
  }

  /** SESSION_INVALID for any session-validation failure; UNAVAILABLE for everything else. */
  private static String errorFor(AlumniAppException e) {
    String code = e.getMessage();
    return code == AlumniSessionService.SESSION_INVALID ||
      code == AlumniSessionService.IDENTITY_REQUIRED
      ? SESSION_INVALID
      : SESSION_ERROR;
  }

  // ---------- helpers (not exposed to the client) ----------

  /**
   * Creates the Task (subject/priority given) unless one with that subject is already open for
   * today. Routes to the first available owner; if the insert fails, retries once with the
   * configured alert owner. When nobody can take it, flags the record and audits. Never throws.
   * Returns the audit outcome.
   */
  private static String raiseAlert(
    Alumni__c a,
    Date today,
    String subject,
    String priority
  ) {
    return raiseAlert(a, today, subject, priority, null, null, 1);
  }

  /**
   * As above with a neutral Task description (may be null), the alumnus's call-back note for
   * Task.App_Callback_Note__c (may be null; kept out of the description and so out of the
   * assignment email) and the number of open Tasks with this subject due today that may exist
   * before a new one is refused ('alreadyOpen').
   */
  private static String raiseAlert(
    Alumni__c a,
    Date today,
    String subject,
    String priority,
    String description,
    String callbackNote,
    Integer maxOpen
  ) {
    Integer open = [
      SELECT COUNT()
      FROM Task
      WHERE
        WhatId = :a.Id
        AND Subject = :subject
        AND ActivityDate = :today
        AND IsClosed = FALSE
      WITH SYSTEM_MODE
    ];
    if (open >= maxOpen) {
      return 'alreadyOpen';
    }
    Id configured = configuredAlertOwner();
    Id primary = routeOwner(a, configured);
    if (primary == null) {
      flagUnrouted(a.Id);
      AlumniAuditService.log(
        a.Id,
        'ALERT_UNROUTED',
        'priority=' + priority + '; reason=noActiveOwner'
      );
      return 'unrouted';
    }
    List<Id> attempts = new List<Id>{ primary };
    if (configured != null && configured != primary) {
      attempts.add(configured);
    }
    String lastError;
    for (Id ownerId : attempts) {
      Savepoint sp = Database.setSavepoint();
      try {
        Task t = buildTask(a.Id, ownerId, subject, priority, today);
        t.Description = description;
        t.App_Callback_Note__c = callbackNote;
        if (forcedTaskFailures > 0) {
          forcedTaskFailures--;
          throw new InjectedFaultException('injected');
        }
        Database.insert(t, AccessLevel.SYSTEM_MODE);
        return 'task=' + t.Id + (ownerId == primary ? '' : '; retried=true');
      } catch (Exception e) {
        Database.rollback(sp);
        lastError = e.getTypeName();
      }
    }
    // Keep the check-in; make the miss visible to staff on the record.
    flagUnrouted(a.Id);
    AlumniAuditService.log(
      a.Id,
      'ALERT_FAILED',
      'priority=' +
        priority +
        '; attempts=' +
        attempts.size() +
        '; type=' +
        lastError
    );
    return 'failed';
  }

  /** Neutral Task (description set by the caller, if any) that asks Salesforce to send the assignment email. */
  private static Task buildTask(
    Id alumniId,
    Id ownerId,
    String subject,
    String priority,
    Date today
  ) {
    Task t = new Task(
      OwnerId = ownerId,
      WhatId = alumniId,
      Subject = subject,
      Priority = priority,
      ActivityDate = today
    );
    t.setOptions(alertDmlOptions());
    return t;
  }

  @TestVisible
  private static Database.DMLOptions alertDmlOptions() {
    Database.DMLOptions o = new Database.DMLOptions();
    o.EmailHeader.triggerUserEmail = true;
    return o;
  }

  private static void flagUnrouted(Id alumniId) {
    Database.update(
      new Alumni__c(Id = alumniId, App_Alert_Unrouted__c = true),
      AccessLevel.SYSTEM_MODE
    );
  }

  /**
   * First available of: Alumni_Coordinator__c (active user), the Alumni__c record owner (active
   * user), the configured alert owner (already validated). Null when none.
   */
  private static Id routeOwner(Alumni__c a, Id configured) {
    Set<Id> candidates = new Set<Id>();
    if (a.Alumni_Coordinator__c != null) {
      candidates.add(a.Alumni_Coordinator__c);
    }
    if (a.OwnerId != null && a.OwnerId.getSobjectType() == User.SObjectType) {
      candidates.add(a.OwnerId);
    }
    Map<Id, User> active = candidates.isEmpty()
      ? new Map<Id, User>()
      : new Map<Id, User>(
          [
            SELECT Id
            FROM User
            WHERE Id IN :candidates AND IsActive = TRUE
            WITH SYSTEM_MODE
          ]
        );
    if (
      a.Alumni_Coordinator__c != null &&
      active.containsKey(a.Alumni_Coordinator__c)
    ) {
      return a.Alumni_Coordinator__c;
    }
    if (a.OwnerId != null && active.containsKey(a.OwnerId)) {
      return a.OwnerId;
    }
    return configured;
  }

  /**
   * Alumni_App_Setting__mdt 'Default'.Alert_Owner_Id__c when it is an active User or a queue
   * that accepts Tasks; otherwise null.
   */
  private static Id configuredAlertOwner() {
    String raw;
    if (alertOwnerOverridden && Test.isRunningTest()) {
      raw = alertOwnerOverride;
    } else {
      Alumni_App_Setting__mdt setting = Alumni_App_Setting__mdt.getInstance(
        SETTING_RECORD
      );
      raw = setting == null ? null : setting.Alert_Owner_Id__c;
    }
    if (String.isBlank(raw)) {
      return null;
    }
    Id ownerId;
    try {
      ownerId = Id.valueOf(raw.trim());
    } catch (Exception e) {
      return null;
    }
    if (ownerId.getSobjectType() == User.SObjectType) {
      return [
          SELECT COUNT()
          FROM User
          WHERE Id = :ownerId AND IsActive = TRUE
          WITH SYSTEM_MODE
        ] > 0
        ? ownerId
        : null;
    }
    if (ownerId.getSobjectType() == Group.SObjectType) {
      return [
          SELECT COUNT()
          FROM QueueSobject
          WHERE QueueId = :ownerId AND SobjectType = 'Task'
          WITH SYSTEM_MODE
        ] > 0
        ? ownerId
        : null;
    }
    return null;
  }

  /**
   * One query (dates only, last STATS_WINDOW_DAYS Denver days, token-resolved alumnus only).
   * Never throws: on any failure returns null so the caller's result is unaffected.
   */
  private static CheckInStats checkInStats(Id alumniId, Date today) {
    try {
      if (forceStatsFailure && Test.isRunningTest()) {
        throw new InjectedFaultException('injected');
      }
      Set<Date> days = checkInDates(alumniId, today);
      CheckInStats s = new CheckInStats();
      s.completedLast30 = days.size();
      Date d = days.contains(today) ? today : today.addDays(-1);
      while (days.contains(d)) {
        s.streakDays++;
        d = d.addDays(-1);
      }
      return s;
    } catch (Exception e) {
      System.debug(
        LoggingLevel.ERROR,
        'AlumniAppController.checkInStats failed: ' + e.getTypeName()
      );
      return null;
    }
  }

  /**
   * America/Denver dates with a check-in among the last STATS_WINDOW_DAYS days ending today, for
   * the token-resolved alumnus only. Reads Check_In_Date__c only.
   */
  private static Set<Date> checkInDates(Id alumniId, Date today) {
    Date windowStart = today.addDays(1 - STATS_WINDOW_DAYS);
    Set<Date> days = new Set<Date>();
    for (Alumni_Check_In__c c : [
      SELECT Check_In_Date__c
      FROM Alumni_Check_In__c
      WHERE
        Alumni__c = :alumniId
        AND Check_In_Date__c >= :windowStart
        AND Check_In_Date__c <= :today
      WITH SYSTEM_MODE
      ORDER BY Check_In_Date__c DESC
      LIMIT 31
    ]) {
      days.add(c.Check_In_Date__c);
    }
    return days;
  }

  /**
   * The Recovery page milestones for a day count, from the same list as nextMilestone: 30, 60, 90
   * days, 6 months, 9 months, 1 year, then every yearly anniversary up to and including the next
   * one not yet reached. The first unreached item is always nextMilestone(days). Labels like the
   * Home ones: "90 days", "6 months", "2 years".
   */
  @TestVisible
  private static List<MilestoneItem> recoveryMilestones(Integer days) {
    List<Integer> marks = new List<Integer>(MILESTONES);
    Integer last = marks[marks.size() - 1];
    while (last <= days) {
      last += 365;
      marks.add(last);
    }
    List<MilestoneItem> items = new List<MilestoneItem>();
    for (Integer m : marks) {
      MilestoneItem item = new MilestoneItem();
      item.days = m;
      item.label = milestoneLabel(m).replace('-day', ' days');
      item.reached = days >= m;
      item.daysAway = Math.max(0, m - days);
      items.add(item);
    }
    return items;
  }

  /** The value trimmed when it is an https:// link with no spaces or quotes; otherwise null. */
  @TestVisible
  private static String httpsOnly(String url) {
    if (String.isBlank(url)) {
      return null;
    }
    String u = url.trim();
    if (
      !u.startsWithIgnoreCase('https://') ||
      u.length() <= 8 ||
      u.containsAny(' \t\r\n"\'<>\\')
    ) {
      return null;
    }
    return u;
  }

  private static String blankToNull(String value) {
    return String.isBlank(value) ? null : value;
  }

  /** The instant America/Denver midnight starts the given calendar date (DST-safe). */
  @TestVisible
  private static Datetime denverStartOfDay(Date d) {
    Datetime gmtMidnight = Datetime.newInstanceGmt(
      d,
      Time.newInstance(0, 0, 0, 0)
    );
    TimeZone tz = TimeZone.getTimeZone(TIME_ZONE);
    Datetime guess = gmtMidnight.addSeconds(-tz.getOffset(gmtMidnight) / 1000);
    return gmtMidnight.addSeconds(-tz.getOffset(guess) / 1000);
  }

  private static void faultPoint() {
    if (forceUnexpectedError && Test.isRunningTest()) {
      throw new InjectedFaultException('injected');
    }
  }

  /**
   * Days in recovery from App_Sobriety_Date__c (alumnus-entered), else Sobriety_Date__c (staff),
   * up to the given America/Denver date. Null when neither is set or the date is in the future.
   */
  @TestVisible
  private static Recovery recoveryFor(Alumni__c a, Date today) {
    Date start = a.App_Sobriety_Date__c != null
      ? a.App_Sobriety_Date__c
      : a.Sobriety_Date__c;
    if (start == null || start > today) {
      return null;
    }
    Recovery r = new Recovery();
    r.daysSober = start.daysBetween(today);
    Milestone m = nextMilestone(r.daysSober);
    r.daysToNextMilestone = m.daysTo;
    r.nextMilestoneLabel = m.label;
    return r;
  }

  /**
   * "Just for today" reading for an America/Denver date: the active Alumni_Daily_Reading__mdt
   * records ordered by DeveloperName, index = days since READING_EPOCH mod the active count. It
   * changes at midnight Denver time with no scheduled job, is the same for everyone all day, and
   * wraps after the last reading. Null when no reading is active. getAll() reads cached metadata
   * (no SOQL); it returns at most the first 255 characters of Body__c, so bodies stay within 255.
   */
  @TestVisible
  private static Alumni_Daily_Reading__mdt dailyReading(Date denverDate) {
    List<Alumni_Daily_Reading__mdt> source = readingsForTest != null &&
      Test.isRunningTest()
      ? readingsForTest
      : Alumni_Daily_Reading__mdt.getAll().values();
    Map<String, Alumni_Daily_Reading__mdt> active = new Map<String, Alumni_Daily_Reading__mdt>();
    for (Alumni_Daily_Reading__mdt r : source) {
      if (
        r.Active__c == true &&
        String.isNotBlank(r.Title__c) &&
        String.isNotBlank(r.Body__c)
      ) {
        active.put(r.DeveloperName, r);
      }
    }
    if (active.isEmpty() || denverDate == null) {
      return null;
    }
    List<String> names = new List<String>(active.keySet());
    names.sort();
    Integer index = Math.mod(
      READING_EPOCH.daysBetween(denverDate),
      names.size()
    );
    if (index < 0) {
      index += names.size();
    }
    return active.get(names[index]);
  }

  /** dailyReading that never throws: Home loads without the card if the readings can't be read. */
  private static Alumni_Daily_Reading__mdt safeDailyReading(Date denverDate) {
    try {
      return dailyReading(denverDate);
    } catch (Exception e) {
      System.debug(
        LoggingLevel.ERROR,
        'AlumniAppController.dailyReading failed: ' + e.getTypeName()
      );
      return null;
    }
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
    return String.valueOf(alumniId) +
      '-' +
      Datetime.newInstanceGmt(d, Time.newInstance(0, 0, 0, 0))
        .formatGmt('yyyyMMdd');
  }

  private static Date denverToday() {
    return denverDate(System.now());
  }

  /** The America/Denver calendar date of an instant. */
  @TestVisible
  private static Date denverDate(Datetime instant) {
    return Date.valueOf(instant.format('yyyy-MM-dd', TIME_ZONE));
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

  /**
   * Unexpected error: undo the call's partial writes, then audit (type only, no message/PHI).
   * alumniId is the token-resolved Id when the session was already validated, else null.
   */
  private static void unexpected(
    Savepoint sp,
    String method,
    Exception e,
    Id alumniId
  ) {
    try {
      Database.rollback(sp);
      AlumniAuditService.log(
        alumniId,
        'CONTROLLER_ERROR',
        'method=' + method + '; type=' + e.getTypeName()
      );
    } catch (Exception ignored) {
      // Nothing more can be done without throwing to the guest.
      System.debug(
        LoggingLevel.ERROR,
        'AlumniAppController.' + method + ' failed: ' + e.getTypeName()
      );
    }
  }
}
