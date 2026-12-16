@IsTest
private class AlumniSessionServiceTest {
  private static final Date DOB = Date.newInstance(1988, 9, 3);

  private static Alumni__c makeAlumnus(Date dob) {
    Alumni__c a = new Alumni__c(
      Phone_Number__c = '(720) 555-0110',
      Patient_DOB__c = dob
    );
    insert a;
    return a;
  }

  /** Mirrors the real path: invite, redeem, start session. */
  private static String signIn(Alumni__c a) {
    String link = AlumniTokenService.createInvite(a.Id, 'SMS');
    Id alumniId = AlumniTokenService.redeem(link);
    return AlumniSessionService.start(alumniId);
  }

  @IsTest
  static void start_storesHashOnly() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    Alumni_App_Session__c s = [
      SELECT Token_Hash__c, Expires_At__c, Identity_Verified__c, Revoked__c
      FROM Alumni_App_Session__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areEqual(AlumniTokenService.hash(raw), s.Token_Hash__c);
    Assert.areNotEqual(raw, s.Token_Hash__c);
    Assert.isFalse(s.Identity_Verified__c);
    Assert.isFalse(s.Revoked__c);
  }

  @IsTest
  static void validate_refusesUntilIdentityVerified() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    String code;
    try {
      AlumniSessionService.validate(raw);
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('IDENTITY_REQUIRED', code);
  }

  @IsTest
  static void validate_slidesExpiryBy30Days() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    Assert.isTrue(AlumniSessionService.verifyIdentity(raw, DOB));
    Alumni_App_Session__c s = [
      SELECT Id
      FROM Alumni_App_Session__c
      WHERE Alumni__c = :a.Id
    ];
    update new Alumni_App_Session__c(
      Id = s.Id,
      Expires_At__c = System.now().addDays(2)
    );

    Test.startTest();
    Id got = AlumniSessionService.validate(raw);
    Test.stopTest();

    Assert.areEqual(a.Id, got);
    Alumni_App_Session__c after = [
      SELECT Expires_At__c, Last_Seen__c
      FROM Alumni_App_Session__c
      WHERE Id = :s.Id
    ];
    Long days =
      (after.Expires_At__c.getTime() - System.now().getTime()) / 86400000L;
    Assert.isTrue(
      days >= 29 && days <= 30,
      'expiry slid to 30 days out, was ' + days
    );
    Assert.isNotNull(after.Last_Seen__c);
  }

  @IsTest
  static void validate_refusesExpiredRevokedAndUnknown() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    AlumniSessionService.verifyIdentity(raw, DOB);
    Alumni_App_Session__c s = [
      SELECT Id
      FROM Alumni_App_Session__c
      WHERE Alumni__c = :a.Id
    ];
    update new Alumni_App_Session__c(
      Id = s.Id,
      Expires_At__c = System.now().addMinutes(-1)
    );

    List<String> codes = new List<String>();
    for (String t : new List<String>{ raw, 'unknown', null }) {
      try {
        AlumniSessionService.validate(t);
      } catch (AlumniAppException e) {
        codes.add(e.getMessage());
      }
    }
    Assert.areEqual(
      new List<String>{
        'SESSION_INVALID',
        'SESSION_INVALID',
        'SESSION_INVALID'
      },
      codes
    );
  }

  @IsTest
  static void revoke_endsAllSessions() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    AlumniSessionService.verifyIdentity(raw, DOB);
    Test.startTest();
    AlumniSessionService.revoke(a.Id);
    Test.stopTest();
    String code;
    try {
      AlumniSessionService.validate(raw);
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('SESSION_INVALID', code);
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_SESSIONS_REVOKED'
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void verifyIdentity_succeedsAndRecordsLogin() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    Test.startTest();
    Boolean ok = AlumniSessionService.verifyIdentity(raw, DOB);
    Test.stopTest();
    Assert.isTrue(ok);
    Assert.isTrue(
      [
        SELECT Identity_Verified__c
        FROM Alumni_App_Session__c
        WHERE Alumni__c = :a.Id
      ]
      .Identity_Verified__c
    );
    Alumni__c after = [
      SELECT First_App_Login__c, Last_App_Login__c, App_Status__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.isNotNull(after.First_App_Login__c);
    Assert.isNotNull(after.Last_App_Login__c);
    Assert.areEqual('Active', after.App_Status__c);
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_LOGIN'
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void verifyIdentity_locksAfterFiveWrongDates() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    Test.startTest();
    for (Integer i = 0; i < 5; i++) {
      Assert.isFalse(
        AlumniSessionService.verifyIdentity(raw, DOB.addDays(i + 1))
      );
    }
    Boolean afterLock = AlumniSessionService.verifyIdentity(raw, DOB);
    Test.stopTest();

    Assert.isFalse(afterLock, 'correct date refused once locked');
    Assert.isFalse(
      [
        SELECT Identity_Verified__c
        FROM Alumni_App_Session__c
        WHERE Alumni__c = :a.Id
      ]
      .Identity_Verified__c
    );
    Assert.areEqual(
      5,
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_IDENTITY_FAILED'
        WITH SYSTEM_MODE
      ]
    );
    Assert.isTrue(
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_IDENTITY_LOCKED'
        WITH SYSTEM_MODE
      ] >= 1
    );
    Assert.areEqual(
      5,
      [SELECT Failed_Attempts__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
      .Failed_Attempts__c
    );
    for (App_Audit_Event__c e : [
      SELECT Metadata_JSON__c, Summary__c
      FROM App_Audit_Event__c
      WITH SYSTEM_MODE
    ]) {
      Assert.isFalse(
        e.Metadata_JSON__c.contains(raw),
        'session token never in audit'
      );
      Assert.isFalse(e.Metadata_JSON__c.contains('1988'), 'DOB never in audit');
    }
  }

  @IsTest
  static void verifyIdentity_newInviteResetsLockout() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    for (Integer i = 0; i < 5; i++) {
      AlumniSessionService.verifyIdentity(raw, DOB.addDays(1));
    }
    Test.startTest();
    String fresh = signIn(a);
    Boolean ok = AlumniSessionService.verifyIdentity(fresh, DOB);
    Test.stopTest();
    Assert.isTrue(ok, 'staff re-invite is the unlock path');
  }

  @IsTest
  static void verifyIdentity_failsWhenDobMissing() {
    Alumni__c a = makeAlumnus(null);
    String raw = signIn(a);
    Test.startTest();
    Boolean ok1 = AlumniSessionService.verifyIdentity(
      raw,
      Date.newInstance(1990, 1, 1)
    );
    Boolean ok2 = AlumniSessionService.verifyIdentity(raw, null);
    Test.stopTest();
    Assert.isFalse(ok1);
    Assert.isFalse(ok2);
    Assert.isFalse(
      [
        SELECT Identity_Verified__c
        FROM Alumni_App_Session__c
        WHERE Alumni__c = :a.Id
      ]
      .Identity_Verified__c
    );
    Assert.isTrue(
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_NEEDS_MANUAL_VERIFICATION'
        WITH SYSTEM_MODE
      ] >= 1
    );
  }

  @IsTest
  static void verifyIdentity_rejectsInvalidSession() {
    String code;
    try {
      AlumniSessionService.verifyIdentity('nope', DOB);
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('SESSION_INVALID', code);
  }

  @IsTest
  static void validate_unknownToken_writesFailureAudit() {
    try {
      AlumniSessionService.validate('unknown-token-value');
      Assert.fail('expected SESSION_INVALID');
    } catch (AlumniAppException e) {
      Assert.areEqual('SESSION_INVALID', e.getMessage());
    }
    List<App_Audit_Event__c> rows = [
      SELECT Metadata_JSON__c
      FROM App_Audit_Event__c
      WHERE Event_Type__c = 'ALUMNI_APP_SESSION_INVALID'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(1, rows.size());
    Assert.isFalse(
      rows[0].Metadata_JSON__c.contains('unknown-token-value'),
      'no token material'
    );
    Map<String, Object> meta = (Map<String, Object>) JSON.deserializeUntyped(
      rows[0].Metadata_JSON__c
    );
    Assert.isNull(meta.get('alumniId'));
  }

  @IsTest
  static void validate_unverifiedSession_writesFailureAudit() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    try {
      AlumniSessionService.validate(raw);
      Assert.fail('expected IDENTITY_REQUIRED');
    } catch (AlumniAppException e) {
      Assert.areEqual('IDENTITY_REQUIRED', e.getMessage());
    }
    List<App_Audit_Event__c> rows = [
      SELECT Metadata_JSON__c
      FROM App_Audit_Event__c
      WHERE Event_Type__c = 'ALUMNI_APP_IDENTITY_REQUIRED'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(1, rows.size());
    Assert.isFalse(rows[0].Metadata_JSON__c.contains(raw));
    Map<String, Object> meta = (Map<String, Object>) JSON.deserializeUntyped(
      rows[0].Metadata_JSON__c
    );
    Assert.areEqual(String.valueOf(a.Id), meta.get('alumniId'));
  }

  @IsTest
  static void verifyIdentity_noDob_setsFlagWithoutCountingAttempt() {
    Alumni__c a = makeAlumnus(null);
    String raw = signIn(a);
    Test.startTest();
    Boolean ok = AlumniSessionService.verifyIdentity(
      raw,
      Date.newInstance(1990, 1, 1)
    );
    Test.stopTest();
    Assert.isFalse(ok);
    Assert.isTrue(
      [SELECT App_Verification_Needed__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Verification_Needed__c
    );
    Assert.areEqual(
      0,
      [SELECT Failed_Attempts__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
      .Failed_Attempts__c
    );
  }

  @IsTest
  static void verifyIdentity_alreadyVerified_returnsTrueWithoutNewLogin() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    Assert.isTrue(AlumniSessionService.verifyIdentity(raw, DOB));
    Test.startTest();
    Boolean again = AlumniSessionService.verifyIdentity(raw, DOB.addDays(3));
    Test.stopTest();
    Assert.isTrue(again, 'verified session stays verified');
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_LOGIN'
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(
      0,
      [SELECT Failed_Attempts__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
      .Failed_Attempts__c
    );
  }

  @IsTest
  static void validate_rejectsOverlongTokenWithoutQuery() {
    try {
      AlumniSessionService.validate('x'.repeat(201));
      Assert.fail('expected SESSION_INVALID');
    } catch (AlumniAppException e) {
      Assert.areEqual('SESSION_INVALID', e.getMessage());
    }
  }

  private static String codeOfValidate(String raw) {
    try {
      AlumniSessionService.validate(raw);
    } catch (AlumniAppException e) {
      return e.getMessage();
    }
    return null;
  }

  @IsTest
  static void validate_refusesLiveSessionWhenStaffSetStatusRevoked() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    Assert.isTrue(AlumniSessionService.verifyIdentity(raw, DOB));
    update new Alumni__c(Id = a.Id, App_Status__c = 'Revoked');

    Assert.areEqual(
      'SESSION_INVALID',
      codeOfValidate(raw),
      'same code as an unknown token'
    );
    Assert.areEqual('SESSION_INVALID', codeOfValidate('unknown'));
    Assert.areEqual(
      'Revoked',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
  }

  @IsTest
  static void verifyIdentity_refusesAndKeepsRevokedStatus() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    update new Alumni__c(Id = a.Id, App_Status__c = 'Revoked');

    String code;
    try {
      AlumniSessionService.verifyIdentity(raw, DOB);
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }

    Assert.areEqual('SESSION_INVALID', code);
    Alumni__c after = [
      SELECT App_Status__c, Last_App_Login__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.areEqual(
      'Revoked',
      after.App_Status__c,
      'never overwritten with Active'
    );
    Assert.isNull(after.Last_App_Login__c, 'no login recorded');
    Assert.isFalse(
      [
        SELECT Identity_Verified__c
        FROM Alumni_App_Session__c
        WHERE Alumni__c = :a.Id
      ]
      .Identity_Verified__c
    );
  }

  @IsTest
  static void revokeAccess_revokesSessionsAndPendingInvitesAndSetsStatus() {
    Alumni__c a = makeAlumnus(DOB);
    String raw = signIn(a);
    AlumniSessionService.verifyIdentity(raw, DOB);
    AlumniTokenService.createInvite(a.Id, 'SMS');

    Test.startTest();
    AlumniSessionService.revokeAccess(a.Id);
    Test.stopTest();

    Assert.areEqual('SESSION_INVALID', codeOfValidate(raw));
    Assert.areEqual(
      'Revoked',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Alumni_Invite__c
        WHERE Alumni__c = :a.Id AND Status__c = 'Pending'
      ]
    );
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_APP_ACCESS_REVOKED'
        WITH SYSTEM_MODE
      ]
    );
  }
}
