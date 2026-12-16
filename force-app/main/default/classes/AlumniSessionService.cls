/**
 * Alumni app sessions: 30-day sliding, hash-only storage, revocable, gated by a
 * date-of-birth identity check.
 *
 * Runs WITHOUT SHARING on purpose: every method is reached by the Experience Cloud guest user,
 * who has no object access. All SOQL/DML is explicit SYSTEM_MODE because at API 68 plain DML
 * enforces field-level security and the guest user has none on these objects. Every query is scoped to the session resolved from the token hash,
 * or to that session's alumni Id. Raw tokens and dates of birth are never stored or logged.
 *
 * Lockout: failed identity attempts are counted on Alumni_Invite__c.Failed_Attempts__c of the
 * alumnus's most recently redeemed invite. After MAX_ATTEMPTS the alumnus cannot verify until
 * staff send a new invite (new invite = new counter). No Platform Cache is used, so it works
 * in Apex tests and survives across requests.
 */
public without sharing class AlumniSessionService {
  public static final Integer SESSION_DAYS = 30;
  public static final Integer MAX_ATTEMPTS = 5;
  public static final String SESSION_INVALID = 'SESSION_INVALID';
  public static final String IDENTITY_REQUIRED = 'IDENTITY_REQUIRED';
  /** Alumni__c.App_Status__c value set by staff ("Revoke app access"). Apex never overwrites it. */
  public static final String STATUS_REVOKED = 'Revoked';

  /** Starts an unverified session and returns the raw session token once. */
  public static String start(Id alumniId) {
    if (alumniId == null) {
      throw new AlumniAppException('ALUMNI_NOT_FOUND');
    }
    String raw = AlumniTokenService.newRawToken();
    Datetime now = System.now();
    Alumni_App_Session__c s = new Alumni_App_Session__c(
      Alumni__c = alumniId,
      Token_Hash__c = AlumniTokenService.hash(raw),
      Expires_At__c = now.addDays(SESSION_DAYS),
      Last_Seen__c = now,
      Identity_Verified__c = false,
      Revoked__c = false
    );
    Database.insert(s, AccessLevel.SYSTEM_MODE);
    AlumniAuditService.log(alumniId, 'SESSION_STARTED', 'session=' + s.Id);
    return raw;
  }

  /**
   * Returns the alumni Id for a live, identity-verified session and slides its expiry to
   * 30 days from now. Throws SESSION_INVALID (unknown, expired, revoked, blank, or the
   * alumnus's App_Status__c is Revoked) or IDENTITY_REQUIRED (session exists but date of birth
   * not yet confirmed).
   */
  public static Id validate(String rawToken) {
    Alumni_App_Session__c s = find(rawToken);
    refuseIfAccessRevoked(s);
    if (!s.Identity_Verified__c) {
      AlumniAuditService.log(s.Alumni__c, IDENTITY_REQUIRED, 'session=' + s.Id);
      throw new AlumniAppException(IDENTITY_REQUIRED);
    }
    Datetime now = System.now();
    s.Expires_At__c = now.addDays(SESSION_DAYS);
    s.Last_Seen__c = now;
    Database.update(s, AccessLevel.SYSTEM_MODE);
    return s.Alumni__c;
  }

  /**
   * Staff "Revoke app access": revokes every live session and every Pending invite, sets
   * App_Status__c = Revoked and writes one APP_ACCESS_REVOKED audit. While the status stays
   * Revoked, validate(), verifyIdentity() and AlumniTokenService.redeem()/createInvite() refuse;
   * staff must change App_Status__c by hand before sending a new link (deliberate decision).
   */
  public static void revokeAccess(Id alumniId) {
    if (alumniId == null) {
      throw new AlumniAppException('ALUMNI_NOT_FOUND');
    }
    List<Alumni_Invite__c> pending = [
      SELECT Id
      FROM Alumni_Invite__c
      WHERE Alumni__c = :alumniId AND Status__c = 'Pending'
      WITH SYSTEM_MODE
    ];
    for (Alumni_Invite__c p : pending) {
      p.Status__c = 'Revoked';
    }
    Database.update(pending, AccessLevel.SYSTEM_MODE);
    revoke(alumniId);
    Database.update(
      new Alumni__c(Id = alumniId, App_Status__c = STATUS_REVOKED),
      AccessLevel.SYSTEM_MODE
    );
    AlumniAuditService.log(
      alumniId,
      'APP_ACCESS_REVOKED',
      'by=' + UserInfo.getUserId() + '; invitesRevoked=' + pending.size()
    );
  }

  /** True when staff have revoked the alumnus's app access (App_Status__c = Revoked). */
  public static Boolean isAccessRevoked(Id alumniId) {
    if (alumniId == null) {
      return false;
    }
    List<Alumni__c> rows = [
      SELECT App_Status__c
      FROM Alumni__c
      WHERE Id = :alumniId
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    return !rows.isEmpty() && rows[0].App_Status__c == STATUS_REVOKED;
  }

  /** Revokes every live session for the alumnus. */
  public static void revoke(Id alumniId) {
    List<Alumni_App_Session__c> live = [
      SELECT Id
      FROM Alumni_App_Session__c
      WHERE Alumni__c = :alumniId AND Revoked__c = FALSE
      WITH SYSTEM_MODE
    ];
    for (Alumni_App_Session__c s : live) {
      s.Revoked__c = true;
    }
    Database.update(live, AccessLevel.SYSTEM_MODE);
    AlumniAuditService.log(
      alumniId,
      'SESSIONS_REVOKED',
      'count=' + live.size()
    );
  }

  /**
   * Confirms date of birth against Alumni__c.Patient_DOB__c. Returns true and marks the
   * session verified on a match. Returns false on mismatch (counted), when locked, or when
   * the record has no date of birth (audited as needing manual verification, not counted).
   * Throws SESSION_INVALID if the session token is not live.
   */
  public static Boolean verifyIdentity(String sessionToken, Date dob) {
    Alumni_App_Session__c s = find(sessionToken);
    refuseIfAccessRevoked(s);
    if (s.Identity_Verified__c) {
      // Already confirmed for this session: no attempt counted, no second LOGIN audit.
      return true;
    }
    Alumni__c a = [
      SELECT Id, Patient_DOB__c, First_App_Login__c, App_Status__c
      FROM Alumni__c
      WHERE Id = :s.Alumni__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    List<Alumni_Invite__c> latest = [
      SELECT Id
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id AND Status__c = 'Redeemed'
      WITH SYSTEM_MODE
      ORDER BY Redeemed_At__c DESC NULLS LAST, Name DESC
      LIMIT 1
    ];
    // Lock the counter row so parallel attempts cannot both read the same count.
    List<Alumni_Invite__c> invites = latest.isEmpty()
      ? latest
      : [
          SELECT Id, Failed_Attempts__c
          FROM Alumni_Invite__c
          WHERE Id = :latest[0].Id
          WITH SYSTEM_MODE
          FOR UPDATE
        ];
    if (invites.isEmpty()) {
      AlumniAuditService.log(
        a.Id,
        'IDENTITY_LOCKED',
        'reason=noRedeemedInvite; session=' + s.Id
      );
      return false;
    }
    Alumni_Invite__c inv = invites[0];
    Integer attempts = inv.Failed_Attempts__c == null
      ? 0
      : inv.Failed_Attempts__c.intValue();
    if (attempts >= MAX_ATTEMPTS) {
      AlumniAuditService.log(
        a.Id,
        'IDENTITY_LOCKED',
        'attempts=' + attempts + '; session=' + s.Id
      );
      return false;
    }
    if (a.Patient_DOB__c == null) {
      // Not counted as an attempt; flag the record so staff verify by hand.
      Database.update(
        new Alumni__c(Id = a.Id, App_Verification_Needed__c = true),
        AccessLevel.SYSTEM_MODE
      );
      AlumniAuditService.log(
        a.Id,
        'NEEDS_MANUAL_VERIFICATION',
        'reason=noDobOnRecord; session=' + s.Id
      );
      return false;
    }
    if (dob == null || dob != a.Patient_DOB__c) {
      attempts++;
      inv.Failed_Attempts__c = attempts;
      Database.update(inv, AccessLevel.SYSTEM_MODE);
      AlumniAuditService.log(
        a.Id,
        'IDENTITY_FAILED',
        'attempt=' + attempts + '; session=' + s.Id
      );
      if (attempts >= MAX_ATTEMPTS) {
        AlumniAuditService.log(
          a.Id,
          'IDENTITY_LOCKED',
          'attempts=' + attempts + '; session=' + s.Id
        );
      }
      return false;
    }

    Datetime now = System.now();
    s.Identity_Verified__c = true;
    s.Last_Seen__c = now;
    Database.update(s, AccessLevel.SYSTEM_MODE);
    Alumni__c upd = new Alumni__c(
      Id = a.Id,
      First_App_Login__c = a.First_App_Login__c == null
        ? now
        : a.First_App_Login__c,
      Last_App_Login__c = now
    );
    if (a.App_Status__c != STATUS_REVOKED) {
      // Never overwrite a staff-set Revoked (already refused above; kept as a second guard).
      upd.App_Status__c = 'Active';
    }
    Database.update(upd, AccessLevel.SYSTEM_MODE);
    AlumniAuditService.log(a.Id, 'LOGIN', 'session=' + s.Id);
    return true;
  }

  /**
   * Refuses a live session whose alumnus has App_Status__c = Revoked with the same
   * SESSION_INVALID as an unknown token (the guest cannot tell the causes apart).
   */
  private static void refuseIfAccessRevoked(Alumni_App_Session__c s) {
    if (isAccessRevoked(s.Alumni__c)) {
      AlumniAuditService.log(
        s.Alumni__c,
        SESSION_INVALID,
        'reason=accessRevoked; session=' + s.Id
      );
      throw new AlumniAppException(SESSION_INVALID);
    }
  }

  /** Live (not revoked, not expired) session for the token, or SESSION_INVALID. */
  private static Alumni_App_Session__c find(String rawToken) {
    if (AlumniTokenService.isMalformed(rawToken)) {
      // No alumni is known and no token material is logged.
      AlumniAuditService.log(null, SESSION_INVALID, 'reason=malformed');
      throw new AlumniAppException(SESSION_INVALID);
    }
    Datetime now = System.now();
    List<Alumni_App_Session__c> rows = [
      SELECT Id, Alumni__c, Identity_Verified__c, Expires_At__c
      FROM Alumni_App_Session__c
      WHERE
        Token_Hash__c = :AlumniTokenService.hash(rawToken.trim())
        AND Revoked__c = FALSE
        AND Expires_At__c > :now
      WITH SYSTEM_MODE
      LIMIT 1
      FOR UPDATE
    ];
    if (rows.isEmpty()) {
      AlumniAuditService.log(
        null,
        SESSION_INVALID,
        'reason=unknownExpiredOrRevoked'
      );
      throw new AlumniAppException(SESSION_INVALID);
    }
    return rows[0];
  }
}
