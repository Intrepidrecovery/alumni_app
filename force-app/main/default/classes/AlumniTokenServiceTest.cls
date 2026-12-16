@IsTest
private class AlumniTokenServiceTest {
  private static Alumni__c makeAlumnus(
    String phone,
    String email,
    Boolean smsOptOut
  ) {
    Alumni__c a = new Alumni__c(
      Phone_Number__c = phone,
      Alumni_Email__c = email,
      SMS_Opt_Out__c = smsOptOut,
      Patient_DOB__c = Date.newInstance(1990, 4, 12)
    );
    insert a;
    return a;
  }

  @IsTest
  static void createInvite_storesHashNotRawToken() {
    Alumni__c a = makeAlumnus('(303) 555-0101', 'one@example.com', false);

    Test.startTest();
    String raw = AlumniTokenService.createInvite(a.Id, 'SMS');
    Test.stopTest();

    Assert.isTrue(String.isNotBlank(raw), 'raw token returned once');
    Assert.isTrue(raw.length() >= 43, '256-bit token, base64url encoded');
    Assert.isFalse(
      raw.contains('+') || raw.contains('/') || raw.contains('='),
      'token is URL-safe'
    );

    Alumni_Invite__c inv = [
      SELECT Token_Hash__c, Status__c, Channel__c, Expires_At__c
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areNotEqual(raw, inv.Token_Hash__c, 'raw token must not be stored');
    Assert.areEqual(
      AlumniTokenService.hash(raw),
      inv.Token_Hash__c,
      'SHA-256 hex of raw token stored'
    );
    Assert.areEqual(64, inv.Token_Hash__c.length());
    Assert.areEqual('Pending', inv.Status__c);
    Assert.areEqual('SMS', inv.Channel__c);

    for (App_Audit_Event__c e : [
      SELECT Metadata_JSON__c, Summary__c
      FROM App_Audit_Event__c
      WITH SYSTEM_MODE
    ]) {
      Assert.isFalse(
        e.Metadata_JSON__c.contains(raw),
        'raw token never in audit'
      );
      Assert.isFalse(e.Summary__c.contains(raw), 'raw token never in audit');
    }
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_INVITE_CREATED'
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void redeem_succeedsOnce_thenFailsWithLinkInvalid() {
    Alumni__c a = makeAlumnus('(303) 555-0102', 'two@example.com', false);
    String raw = AlumniTokenService.createInvite(a.Id, 'SMS');

    Test.startTest();
    Id got = AlumniTokenService.redeem(raw);
    String code;
    try {
      AlumniTokenService.redeem(raw);
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Test.stopTest();

    Assert.areEqual(a.Id, got);
    Assert.areEqual('LINK_INVALID', code, 'second use refused');
    Alumni_Invite__c inv = [
      SELECT Status__c, Redeemed_At__c
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areEqual('Redeemed', inv.Status__c);
    Assert.isNotNull(inv.Redeemed_At__c);
  }

  @IsTest
  static void redeem_failsAfter72Hours() {
    Alumni__c a = makeAlumnus('(303) 555-0103', 'three@example.com', false);
    String raw = AlumniTokenService.createInvite(a.Id, 'Email');
    Alumni_Invite__c inv = [
      SELECT Id, Expires_At__c, CreatedDate
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id
    ];
    Long hours =
      (inv.Expires_At__c.getTime() - System.now().getTime()) / 3600000L;
    Assert.isTrue(hours >= 71 && hours <= 72, 'expires 72 hours out');
    inv.Expires_At__c = System.now().addMinutes(-1);
    update inv;

    String code;
    Test.startTest();
    try {
      AlumniTokenService.redeem(raw);
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Test.stopTest();

    Assert.areEqual('LINK_INVALID', code);
    Assert.areEqual(
      'Expired',
      [SELECT Status__c FROM Alumni_Invite__c WHERE Id = :inv.Id].Status__c
    );
  }

  @IsTest
  static void redeem_rejectsBlankAndUnknownGenerically() {
    for (
      String bad : new List<String>{
        null,
        '',
        '   ',
        'not-a-real-token',
        '<script>'
      }
    ) {
      String code;
      try {
        AlumniTokenService.redeem(bad);
      } catch (AlumniAppException e) {
        code = e.getMessage();
      }
      Assert.areEqual('LINK_INVALID', code, 'generic failure for: ' + bad);
    }
    Assert.isTrue(
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_REDEEM_FAILED'
        WITH SYSTEM_MODE
      ] > 0
    );
  }

  @IsTest
  static void createInvite_refusesOptedOutAlumnus() {
    Alumni__c a = makeAlumnus('(303) 555-0104', null, true);
    String code;
    Test.startTest();
    try {
      AlumniTokenService.createInvite(a.Id, 'SMS');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Test.stopTest();
    Assert.areEqual('OPTED_OUT', code);
    Assert.areEqual(0, [SELECT COUNT() FROM Alumni_Invite__c]);
  }

  @IsTest
  static void createInvite_refusesWhenNoContactMethod() {
    Alumni__c a = makeAlumnus(null, null, false);
    String code;
    try {
      AlumniTokenService.createInvite(a.Id, 'Email');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('NO_CONTACT_METHOD', code);
  }

  @IsTest
  static void createInvite_refusesSharedPhone() {
    Alumni__c a = makeAlumnus('(303) 555-0199', 'a@example.com', false);
    makeAlumnus('303.555.0199', 'b@example.com', false);
    String code;
    Test.startTest();
    try {
      AlumniTokenService.createInvite(a.Id, 'SMS');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Test.stopTest();
    Assert.areEqual('DUPLICATE_CONTACT', code);
    Assert.areEqual(0, [SELECT COUNT() FROM Alumni_Invite__c]);
  }

  @IsTest
  static void createInvite_refusesSharedEmail() {
    Alumni__c a = makeAlumnus('(303) 555-0201', 'shared@example.com', false);
    makeAlumnus('(303) 555-0202', 'Shared@Example.com', false);
    String code;
    try {
      AlumniTokenService.createInvite(a.Id, 'Email');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('DUPLICATE_CONTACT', code);
  }

  @IsTest
  static void createInvite_revokesEarlierPendingInvite() {
    Alumni__c a = makeAlumnus('(303) 555-0301', 'r@example.com', false);
    String first = AlumniTokenService.createInvite(a.Id, 'SMS');
    String second = AlumniTokenService.createInvite(a.Id, 'SMS');
    String code;
    try {
      AlumniTokenService.redeem(first);
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('LINK_INVALID', code, 'superseded link no longer works');
    Assert.areEqual(a.Id, AlumniTokenService.redeem(second));
  }

  @IsTest
  static void createInvite_blankChannelFollowsPreferenceAndOptOut() {
    Alumni__c prefersEmail = makeAlumnus(
      '(303) 555-0401',
      'pe@example.com',
      false
    );
    prefersEmail.Preferred_Contact_Method__c = 'Email';
    update prefersEmail;
    Alumni__c optedOut = makeAlumnus('(303) 555-0402', 'oo@example.com', true);
    Alumni__c phoneOnly = makeAlumnus('(303) 555-0403', null, false);

    AlumniTokenService.createInvite(prefersEmail.Id, null);
    AlumniTokenService.createInvite(optedOut.Id, '');
    AlumniTokenService.createInvite(phoneOnly.Id, null);

    Map<Id, String> byAlumni = new Map<Id, String>();
    for (Alumni_Invite__c i : [
      SELECT Alumni__c, Channel__c
      FROM Alumni_Invite__c
    ]) {
      byAlumni.put(i.Alumni__c, i.Channel__c);
    }
    Assert.areEqual('Email', byAlumni.get(prefersEmail.Id));
    Assert.areEqual(
      'Email',
      byAlumni.get(optedOut.Id),
      'SMS opt-out falls back to email'
    );
    Assert.areEqual('SMS', byAlumni.get(phoneOnly.Id));

    String code;
    try {
      AlumniTokenService.createInvite(phoneOnly.Id, 'Pigeon');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('INVALID_CHANNEL', code);
  }

  @IsTest
  static void createInvite_manualChannel_allowsAlumnusWithNoContactMethod() {
    Alumni__c a = makeAlumnus(null, null, true);
    String raw = AlumniTokenService.createInvite(a.Id, 'Manual');
    Assert.isTrue(String.isNotBlank(raw));
    Assert.areEqual(
      'Manual',
      [SELECT Channel__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
      .Channel__c
    );
    Assert.areEqual(a.Id, AlumniTokenService.redeem(raw));

    Alumni__c gone = new Alumni__c();
    insert gone;
    Id missing = gone.Id;
    delete gone;
    String code;
    try {
      AlumniTokenService.createInvite(missing, 'Manual');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    } catch (DmlException e) {
      code = 'DML';
    }
    Assert.areEqual(
      'ALUMNI_NOT_FOUND',
      code,
      'manual still needs a real alumnus'
    );
  }

  @IsTest
  static void createInvite_explicitEmailChannel_overridesTextPreference() {
    Alumni__c a = makeAlumnus('(303) 555-0501', 'pref@example.com', false);
    a.Preferred_Contact_Method__c = 'Text';
    update a;
    AlumniTokenService.createInvite(a.Id, 'Email');
    Assert.areEqual(
      'Email',
      [SELECT Channel__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
      .Channel__c
    );
  }

  @IsTest
  static void createInvite_explicitSmsStillRefusedWhenOptedOut() {
    Alumni__c a = makeAlumnus('(303) 555-0502', 'oo2@example.com', true);
    a.Preferred_Contact_Method__c = 'Text';
    update a;
    String code;
    try {
      AlumniTokenService.createInvite(a.Id, 'SMS');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('OPTED_OUT', code);
  }

  @IsTest
  static void redeem_rejectsTokenLongerThan200Characters() {
    String code;
    try {
      AlumniTokenService.redeem('a'.repeat(201));
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('LINK_INVALID', code);
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM App_Audit_Event__c
        WHERE Event_Type__c = 'ALUMNI_APP_REDEEM_FAILED'
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void redeem_refusesPendingLinkWhenStatusRevoked() {
    Alumni__c a = makeAlumnus('(303) 555-0191', 'rv@example.com', false);
    String raw = AlumniTokenService.createInvite(a.Id, 'SMS');
    update new Alumni__c(Id = a.Id, App_Status__c = 'Revoked');

    String code;
    try {
      AlumniTokenService.redeem(raw);
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }

    Assert.areEqual(
      'LINK_INVALID',
      code,
      'same neutral code as an unknown link'
    );
    Assert.areEqual(
      'Revoked',
      [SELECT Status__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id].Status__c
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_App_Session__c WHERE Alumni__c = :a.Id]
    );
  }

  @IsTest
  static void createInvite_refusedWhileStatusRevoked() {
    Alumni__c a = makeAlumnus('(303) 555-0192', 'rv2@example.com', false);
    update new Alumni__c(Id = a.Id, App_Status__c = 'Revoked');
    String code;
    try {
      AlumniTokenService.createInvite(a.Id, 'Manual');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('ACCESS_REVOKED', code);
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
    );
  }
}
