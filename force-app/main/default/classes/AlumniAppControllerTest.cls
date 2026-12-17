@IsTest
private class AlumniAppControllerTest {
  private static final Date DOB = Date.newInstance(1990, 4, 12);
  private static final String TASK_SUBJECT = 'Alumni app check-in needs follow-up';

  private static Alumni__c makeAlumnus(String firstName, Id coordinatorId) {
    Alumni__c a = new Alumni__c(
      Alumni_First_Name__c = firstName,
      Patient_DOB__c = DOB,
      Alumni_Coordinator__c = coordinatorId
    );
    insert a;
    return a;
  }

  /** Invite (Manual, no contact checks), redeem through the controller, confirm DOB. */
  private static String signIn(Alumni__c a) {
    String session = redeemOnly(a);
    Assert.isTrue(
      AlumniAppController.confirmIdentity(session, DOB).ok,
      'identity confirmed'
    );
    return session;
  }

  private static String redeemOnly(Alumni__c a) {
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');
    AlumniAppController.SessionResult r = AlumniAppController.redeemLink(link);
    Assert.isTrue(r.ok, 'redeem ok');
    return r.sessionToken;
  }

  private static Date denverToday() {
    return Date.valueOf(System.now().format('yyyy-MM-dd', 'America/Denver'));
  }

  private static Integer auditCount(String eventType) {
    return [
      SELECT COUNT()
      FROM App_Audit_Event__c
      WHERE Event_Type__c = :eventType
      WITH SYSTEM_MODE
    ];
  }

  private static Id otherActiveUserId() {
    List<User> users = [
      SELECT Id
      FROM User
      WHERE
        IsActive = TRUE
        AND UserType = 'Standard'
        AND Id != :UserInfo.getUserId()
      LIMIT 1
    ];
    Assert.isFalse(users.isEmpty(), 'org needs a second active standard user');
    return users[0].Id;
  }

  // ---------- redeemLink ----------

  @IsTest
  static void redeemLink_validLinkReturnsUnverifiedSession() {
    Alumni__c a = makeAlumnus('Riley', null);
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');

    AlumniAppController.SessionResult r = AlumniAppController.redeemLink(link);

    Assert.isTrue(r.ok);
    Assert.isNotNull(r.sessionToken);
    Assert.isTrue(r.needsIdentity);
    Assert.isTrue(r.needsFirstRun);
    Assert.isNull(r.error);
    Alumni_App_Session__c s = [
      SELECT Alumni__c, Identity_Verified__c
      FROM Alumni_App_Session__c
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(a.Id, s.Alumni__c);
    Assert.isFalse(s.Identity_Verified__c);
  }

  @IsTest
  static void redeemLink_everyFailureReturnsTheSameNeutralResult() {
    Alumni__c a = makeAlumnus('Riley', null);
    String used = AlumniTokenService.createInvite(a.Id, 'Manual');
    AlumniAppController.redeemLink(used);
    String expired = AlumniTokenService.createInvite(a.Id, 'Manual');
    Alumni_Invite__c inv = [
      SELECT Id
      FROM Alumni_Invite__c
      WHERE Status__c = 'Pending'
      WITH SYSTEM_MODE
    ];
    update new Alumni_Invite__c(
      Id = inv.Id,
      Expires_At__c = System.now().addMinutes(-5)
    );

    Set<String> shapes = new Set<String>();
    for (
      String t : new List<String>{
        used,
        expired,
        'unknown-token',
        '',
        null,
        '<script>alert(1)</script>'
      }
    ) {
      AlumniAppController.SessionResult r = AlumniAppController.redeemLink(t);
      Assert.isFalse(r.ok);
      Assert.isNull(r.sessionToken);
      shapes.add(JSON.serialize(r));
    }
    Assert.areEqual(1, shapes.size(), 'all failures look identical: ' + shapes);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Alumni_App_Session__c WITH SYSTEM_MODE],
      'no session for failures'
    );
  }

  @IsTest
  static void redeemLink_failedCallStillCommitsFailureAuditAndExpiredStatus() {
    Alumni__c a = makeAlumnus('Riley', null);
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');
    Alumni_Invite__c inv = [SELECT Id FROM Alumni_Invite__c WITH SYSTEM_MODE];
    update new Alumni_Invite__c(
      Id = inv.Id,
      Expires_At__c = System.now().addMinutes(-5)
    );

    // No try/catch here: an escaping exception would fail the test (and in production
    // would roll back the writes below). The controller must swallow it.
    Test.startTest();
    AlumniAppController.SessionResult r = AlumniAppController.redeemLink(link);
    Test.stopTest();

    Assert.isFalse(r.ok);
    Assert.areEqual(AlumniAppController.LINK_ERROR, r.error);
    Assert.areEqual(
      1,
      auditCount('ALUMNI_APP_REDEEM_FAILED'),
      'failure audit row survives'
    );
    Assert.areEqual(
      'Expired',
      [
        SELECT Status__c
        FROM Alumni_Invite__c
        WHERE Id = :inv.Id
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
  }

  // ---------- confirmIdentity ----------

  @IsTest
  static void confirmIdentity_wrongDateReturnsFalseAndAuditSurvives() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = redeemOnly(a);

    Boolean ok = AlumniAppController.confirmIdentity(session, DOB.addDays(1))
      .ok;

    Assert.isFalse(ok);
    Assert.areEqual(1, auditCount('ALUMNI_APP_IDENTITY_FAILED'));
    Assert.areEqual(
      1,
      [SELECT Failed_Attempts__c FROM Alumni_Invite__c WITH SYSTEM_MODE]
      .Failed_Attempts__c
    );
  }

  @IsTest
  static void confirmIdentity_unknownSessionReturnsFalseWithoutThrowing() {
    Assert.isFalse(AlumniAppController.confirmIdentity('nope', DOB).ok);
    Assert.isFalse(AlumniAppController.confirmIdentity(null, null).ok);
    Assert.areEqual(2, auditCount('ALUMNI_APP_SESSION_INVALID'));
  }

  @IsTest
  static void confirmIdentity_noDobFlagsRecordForStaff() {
    Alumni__c a = new Alumni__c(Alumni_First_Name__c = 'Riley');
    insert a;
    String session = redeemOnly(a);

    Assert.isFalse(AlumniAppController.confirmIdentity(session, DOB).ok);
    Assert.isTrue(
      [SELECT App_Verification_Needed__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Verification_Needed__c
    );
  }

  // ---------- completeFirstRun ----------

  @IsTest
  static void completeFirstRun_storesAppFieldsAndNeverTouchesSobrietyDate() {
    Alumni__c a = makeAlumnus('Riley', null);
    Date staffDate = Date.newInstance(2025, 1, 1);
    update new Alumni__c(Id = a.Id, Sobriety_Date__c = staffDate);
    String session = signIn(a);
    Date mine = denverToday().addDays(-40);

    Boolean ok = AlumniAppController.completeFirstRun(
        session,
        mine,
        true,
        'Email'
      )
      .ok;

    Assert.isTrue(ok);
    Alumni__c after = [
      SELECT
        Sobriety_Date__c,
        App_Sobriety_Date__c,
        App_Consent_Date__c,
        App_Reminder_Preference__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.areEqual(staffDate, after.Sobriety_Date__c, 'staff field untouched');
    Assert.areEqual(mine, after.App_Sobriety_Date__c);
    Assert.isNotNull(after.App_Consent_Date__c);
    Assert.areEqual('Email', after.App_Reminder_Preference__c);
    Assert.isFalse(AlumniAppController.getHome(session).needsFirstRun);
  }

  @IsTest
  static void completeFirstRun_refusesWithoutConsentOrWithBadInput() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    Assert.isFalse(
      AlumniAppController.completeFirstRun(
          session,
          denverToday(),
          false,
          'None'
        )
        .ok
    );
    Assert.isFalse(
      AlumniAppController.completeFirstRun(
          session,
          denverToday().addDays(1),
          true,
          'None'
        )
        .ok
    );
    Assert.isFalse(
      AlumniAppController.completeFirstRun(
          session,
          denverToday(),
          true,
          'Carrier pigeon'
        )
        .ok
    );
    Assert.isFalse(
      AlumniAppController.completeFirstRun('nope', denverToday(), true, 'None')
        .ok
    );

    Alumni__c after = [
      SELECT App_Consent_Date__c, App_Sobriety_Date__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.isNull(after.App_Consent_Date__c);
    Assert.isNull(after.App_Sobriety_Date__c);
  }

  @IsTest
  static void completeFirstRun_blankDateAndPreferenceDefaultsToNone() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    Assert.isTrue(
      AlumniAppController.completeFirstRun(session, null, true, null).ok
    );
    Alumni__c after = [
      SELECT App_Sobriety_Date__c, App_Reminder_Preference__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.isNull(after.App_Sobriety_Date__c);
    Assert.areEqual('None', after.App_Reminder_Preference__c);
  }

  // ---------- updateSobrietyDate ----------

  @IsTest
  static void updateSobrietyDate_writesOnlyAppDate() {
    Alumni__c a = makeAlumnus('Riley', null);
    Date staffDate = Date.newInstance(2025, 1, 1);
    update new Alumni__c(Id = a.Id, Sobriety_Date__c = staffDate);
    String session = signIn(a);
    Assert.isTrue(
      AlumniAppController.completeFirstRun(session, null, true, 'Email').ok
    );
    Datetime consentBefore = [
      SELECT App_Consent_Date__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ]
    .App_Consent_Date__c;
    Date mine = denverToday().addDays(-87);

    Boolean ok = AlumniAppController.updateSobrietyDate(session, mine).ok;

    Assert.isTrue(ok);
    Alumni__c after = [
      SELECT
        Sobriety_Date__c,
        App_Sobriety_Date__c,
        App_Consent_Date__c,
        App_Reminder_Preference__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.areEqual(mine, after.App_Sobriety_Date__c);
    Assert.areEqual(staffDate, after.Sobriety_Date__c, 'staff field untouched');
    Assert.areEqual(
      'Email',
      after.App_Reminder_Preference__c,
      'reminder preference unchanged'
    );
    Assert.areEqual(
      consentBefore,
      after.App_Consent_Date__c,
      'consent date unchanged'
    );
    Assert.areEqual(87, AlumniAppController.getHome(session).daysSober);
    Assert.areEqual(
      1,
      auditCount('ALUMNI_APP_SOBRIETY_DATE_UPDATED'),
      'audited'
    );
  }

  @IsTest
  static void updateSobrietyDate_refusesFutureOldOrMissingDate() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    Assert.isFalse(
      AlumniAppController.updateSobrietyDate(session, denverToday().addDays(1))
        .ok
    );
    Assert.isFalse(
      AlumniAppController.updateSobrietyDate(
          session,
          denverToday().addYears(-101)
        )
        .ok
    );
    Assert.isFalse(AlumniAppController.updateSobrietyDate(session, null).ok);

    Assert.isNull(
      [SELECT App_Sobriety_Date__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Sobriety_Date__c
    );
    Assert.areEqual(
      3,
      auditCount('ALUMNI_APP_SOBRIETY_DATE_REJECTED'),
      'refusals audited'
    );
  }

  @IsTest
  static void updateSobrietyDate_refusesUnknownOrUnverifiedSession() {
    Alumni__c a = makeAlumnus('Riley', null);
    String unverified = redeemOnly(a);

    Assert.isFalse(
      AlumniAppController.updateSobrietyDate('nope', denverToday()).ok
    );
    Assert.isFalse(
      AlumniAppController.updateSobrietyDate(null, denverToday()).ok
    );
    Assert.isFalse(
      AlumniAppController.updateSobrietyDate(unverified, denverToday()).ok
    );

    Assert.isNull(
      [SELECT App_Sobriety_Date__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Sobriety_Date__c
    );
  }

  @IsTest
  static void updateSobrietyDate_keepsReminderPreference() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    Assert.isTrue(
      AlumniAppController.completeFirstRun(session, null, true, 'Text').ok
    );

    Assert.isTrue(
      AlumniAppController.updateSobrietyDate(
          session,
          denverToday().addDays(-10)
        )
        .ok
    );

    Assert.areEqual(
      'Text',
      [SELECT App_Reminder_Preference__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Reminder_Preference__c
    );
  }

  // ---------- getHome ----------

  @IsTest
  static void getHome_returnsOnlyOwnData() {
    Id coordinator = otherActiveUserId();
    Alumni__c a = makeAlumnus('Riley', coordinator);
    Alumni__c b = makeAlumnus('Jordan', null);
    String sa = signIn(a);
    String sb = signIn(b);

    AlumniAppController.HomeData ha = AlumniAppController.getHome(sa);
    AlumniAppController.HomeData hb = AlumniAppController.getHome(sb);

    Assert.isTrue(ha.ok);
    Assert.areEqual('Riley', ha.firstName);
    Assert.areEqual(
      [SELECT Name FROM User WHERE Id = :coordinator].Name,
      ha.coordinatorName
    );
    Assert.areEqual('Jordan', hb.firstName);
    Assert.isNull(hb.coordinatorName);
    Assert.isFalse(ha.checkedInToday);
  }

  @IsTest
  static void getHome_rejectsUnknownOrRevokedSession() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    AlumniSessionService.revoke(a.Id);

    Set<String> shapes = new Set<String>();
    for (String t : new List<String>{ session, 'unknown', '', null }) {
      AlumniAppController.HomeData h = AlumniAppController.getHome(t);
      Assert.isFalse(h.ok);
      Assert.isNull(h.firstName);
      Assert.areEqual(AlumniAppController.SESSION_INVALID, h.error);
      shapes.add(JSON.serialize(h));
    }
    Assert.areEqual(1, shapes.size());
  }

  @IsTest
  static void getHome_rejectsSessionWithoutIdentityVerified() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = redeemOnly(a);

    AlumniAppController.HomeData h = AlumniAppController.getHome(session);

    Assert.isFalse(h.ok);
    Assert.isNull(h.firstName);
    Assert.isNull(h.daysSober);
    Assert.areEqual(
      JSON.serialize(AlumniAppController.getHome('unknown')),
      JSON.serialize(h),
      'same as unknown'
    );
    Assert.areEqual(
      1,
      auditCount('ALUMNI_APP_IDENTITY_REQUIRED'),
      'audit survives'
    );
  }

  @IsTest
  static void getHome_countsDaysFromAppSobrietyDateThenStaffDate() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.HomeData none = AlumniAppController.getHome(session);
    Assert.isTrue(none.ok);
    Assert.isNull(none.daysSober, 'UI asks for a date');
    Assert.isNull(none.daysToNextMilestone);

    update new Alumni__c(
      Id = a.Id,
      Sobriety_Date__c = denverToday().addDays(-10)
    );
    Assert.areEqual(
      10,
      AlumniAppController.getHome(session).daysSober,
      'falls back to staff date'
    );

    update new Alumni__c(
      Id = a.Id,
      App_Sobriety_Date__c = denverToday().addDays(-87)
    );
    AlumniAppController.HomeData h = AlumniAppController.getHome(session);
    Assert.areEqual(87, h.daysSober, 'app date wins');
    Assert.areEqual(3, h.daysToNextMilestone);
    Assert.areEqual('90-day', h.nextMilestoneLabel);
  }

  @IsTest
  static void nextMilestone_followsScheduleThenYearly() {
    Map<Integer, String> expected = new Map<Integer, String>{
      0 => '30|30-day',
      29 => '1|30-day',
      30 => '30|60-day',
      61 => '29|90-day',
      90 => '90|6 months',
      200 => '70|9 months',
      300 => '65|1 year',
      365 => '365|2 years',
      800 => '295|3 years'
    };
    for (Integer d : expected.keySet()) {
      AlumniAppController.Milestone m = AlumniAppController.nextMilestone(d);
      Assert.areEqual(expected.get(d), m.daysTo + '|' + m.label, 'days=' + d);
    }
  }

  // ---------- submitCheckIn ----------

  @IsTest
  static void submitCheckIn_createsOneRecordPerMountainDay() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.CheckInResult r1 = AlumniAppController.submitCheckIn(
      session,
      'Good',
      'None',
      'first',
      false
    );
    AlumniAppController.CheckInResult r2 = AlumniAppController.submitCheckIn(
      session,
      'Great',
      'Mild',
      'second',
      true
    );

    Assert.isTrue(r1.ok);
    Assert.isTrue(r2.ok);
    List<Alumni_Check_In__c> rows = [
      SELECT
        Mood__c,
        Cravings__c,
        Note__c,
        Wants_Follow_Up__c,
        Check_In_Date__c,
        Alumni_Day_Key__c
      FROM Alumni_Check_In__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areEqual(1, rows.size(), 'second submit updates the same day row');
    Assert.areEqual(
      'Good',
      rows[0].Mood__c,
      'more severe mood of the day kept'
    );
    Assert.areEqual('Mild', rows[0].Cravings__c, 'more severe cravings kept');
    Assert.isTrue(
      rows[0].Note__c.startsWith('first\nUpdate '),
      rows[0].Note__c
    );
    Assert.isTrue(rows[0].Note__c.endsWith(' MT: second'), rows[0].Note__c);
    Assert.isTrue(rows[0].Wants_Follow_Up__c);
    Assert.areEqual(denverToday(), rows[0].Check_In_Date__c);
    Assert.areEqual(
      AlumniAppController.dayKey(a.Id, denverToday()),
      rows[0].Alumni_Day_Key__c
    );
    Assert.isTrue(AlumniAppController.getHome(session).checkedInToday);
  }

  @IsTest
  static void submitCheckIn_truncatesNoteAt2000Characters() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    String markup = '<b>bold</b> <script>alert("x")</script> & ';
    String longNote = markup + 'x'.repeat(2500);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Okay',
      'None',
      longNote,
      false
    );

    Assert.isTrue(r.ok);
    String stored = [
      SELECT Note__c
      FROM Alumni_Check_In__c
      WHERE Alumni__c = :a.Id
    ]
    .Note__c;
    Assert.areEqual(2000, stored.length());
    Assert.areEqual(
      longNote.left(2000),
      stored,
      'markup kept as plain text, unchanged'
    );
    Assert.isTrue(stored.startsWith(markup));
  }

  @IsTest
  static void submitCheckIn_strugglingCreatesHighPriorityTaskForCoordinator() {
    Id coordinator = otherActiveUserId();
    Alumni__c a = makeAlumnus('Riley', coordinator);
    String session = signIn(a);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Struggling',
      'Mild',
      'rough day',
      false
    );

    Assert.isTrue(r.ok);
    Assert.isTrue(r.showSupport);
    Task t = [
      SELECT
        OwnerId,
        Priority,
        Subject,
        Description,
        WhatId,
        ActivityDate,
        Status
      FROM Task
      WHERE WhatId = :a.Id
    ];
    Assert.areEqual(coordinator, t.OwnerId);
    Assert.areEqual('High', t.Priority);
    Assert.areEqual(TASK_SUBJECT, t.Subject);
    Assert.isNull(t.Description, 'no health details on the task');
    Assert.areEqual(denverToday(), t.ActivityDate);
  }

  @IsTest
  static void submitCheckIn_strugglingWithNoCoordinatorRoutesToOnCallQueue() {
    // On-call fallback: the Alumni__c record owner (documented in the Task 3 report).
    Alumni__c a = makeAlumnus('Riley', null);
    Id owner = [SELECT OwnerId FROM Alumni__c WHERE Id = :a.Id].OwnerId;
    String session = signIn(a);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Need support',
      'None',
      null,
      false
    );

    Assert.isTrue(r.showSupport);
    Task t = [SELECT OwnerId, Priority, Subject FROM Task WHERE WhatId = :a.Id];
    Assert.areEqual(owner, t.OwnerId);
    Assert.areEqual('High', t.Priority);
    Assert.areEqual(TASK_SUBJECT, t.Subject);
  }

  @IsTest
  static void submitCheckIn_highCravingsShowsSupportAndCalmDayDoesNot() {
    Alumni__c a = makeAlumnus('Riley', null);
    Alumni__c b = makeAlumnus('Jordan', null);
    String sa = signIn(a);
    String sb = signIn(b);

    AlumniAppController.CheckInResult high = AlumniAppController.submitCheckIn(
      sa,
      'Good',
      'High',
      null,
      false
    );
    AlumniAppController.CheckInResult calm = AlumniAppController.submitCheckIn(
      sb,
      'Good',
      'Mild',
      null,
      false
    );

    Assert.isTrue(high.showSupport);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Task WHERE WhatId = :a.Id AND Priority = 'High']
    );
    Assert.isTrue(calm.ok);
    Assert.isFalse(calm.showSupport);
    Assert.areEqual(0, [SELECT COUNT() FROM Task WHERE WhatId = :b.Id]);
  }

  @IsTest
  static void submitCheckIn_strugglingTwiceSameDayCreatesOneTask() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.submitCheckIn(
      session,
      'Struggling',
      'High',
      null,
      false
    );
    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Need support',
      'High',
      null,
      false
    );

    Assert.isTrue(r.showSupport);
    Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
  }

  @IsTest
  static void submitCheckIn_updatesAlumniAppFieldsAndStatusActive() {
    Alumni__c a = makeAlumnus('Riley', null);
    Date staffCheckin = Date.newInstance(2026, 1, 2);
    update new Alumni__c(Id = a.Id, Last_Checkin_Date__c = staffCheckin);
    String session = signIn(a);
    Datetime firstLogin = [
      SELECT First_App_Login__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ]
    .First_App_Login__c;
    update new Alumni__c(Id = a.Id, App_Status__c = 'Lapsing');

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Okay',
      'None',
      null,
      false
    );

    Assert.isTrue(r.ok);
    Assert.isFalse(r.showSupport);
    Alumni__c after = [
      SELECT
        App_Last_Check_In__c,
        Last_Check_In_Mood__c,
        App_Status__c,
        First_App_Login__c,
        Last_App_Login__c,
        Last_Checkin_Date__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.areEqual(denverToday(), after.App_Last_Check_In__c);
    Assert.areEqual('Okay', after.Last_Check_In_Mood__c);
    Assert.areEqual('Active', after.App_Status__c);
    Assert.areEqual(firstLogin, after.First_App_Login__c, 'first login kept');
    Assert.isNotNull(after.Last_App_Login__c);
    Assert.areEqual(
      staffCheckin,
      after.Last_Checkin_Date__c,
      'staff field untouched'
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_CHECK_IN'));
  }

  @IsTest
  static void submitCheckIn_badSessionOrInputSavesNothingButStillShowsSupport() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.CheckInResult bad = AlumniAppController.submitCheckIn(
      'unknown',
      'Struggling',
      'High',
      'x',
      false
    );
    AlumniAppController.CheckInResult badMood = AlumniAppController.submitCheckIn(
      session,
      'Ecstatic',
      'None',
      null,
      false
    );
    AlumniAppController.CheckInResult noCravings = AlumniAppController.submitCheckIn(
      session,
      'Good',
      null,
      null,
      false
    );

    Assert.isFalse(bad.ok);
    Assert.isTrue(
      bad.showSupport,
      'crisis info still shown from what was typed'
    );
    Assert.areEqual(AlumniAppController.SESSION_INVALID, bad.error);
    Assert.isFalse(badMood.ok);
    Assert.areEqual(
      AlumniAppController.SESSION_ERROR,
      badMood.error,
      'refused input is not a session problem'
    );
    Assert.isFalse(badMood.showSupport);
    Assert.isFalse(noCravings.ok);
    Assert.areEqual(0, [SELECT COUNT() FROM Alumni_Check_In__c]);
    Assert.areEqual(0, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
  }

  @IsTest
  static void submitCheckIn_worksAsAlumniSiteGuestUser() {
    // The real guest user of the Intrepid Connect LWR site (Site Intrepid_Connect1).
    List<Site> sites = [
      SELECT GuestUserId
      FROM Site
      WHERE Name = 'Intrepid_Connect1'
      LIMIT 1
    ];
    Assert.isFalse(
      sites.isEmpty() || sites[0].GuestUserId == null,
      'Expected the Intrepid Connect site (Intrepid_Connect1) with a guest user in this org.'
    );
    List<User> guests = [
      SELECT Id
      FROM User
      WHERE
        Id = :sites[0].GuestUserId
        AND UserType = 'Guest'
        AND IsActive = TRUE
    ];
    Assert.isFalse(guests.isEmpty(), 'Intrepid Connect guest user is active');
    Alumni__c a = makeAlumnus('Riley', null);
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');

    AlumniAppController.CheckInResult r;
    AlumniAppController.HomeData h;
    System.runAs(guests[0]) {
      AlumniAppController.SessionResult s = AlumniAppController.redeemLink(
        link
      );
      Assert.isTrue(s.ok);
      Assert.isTrue(
        AlumniAppController.confirmIdentity(s.sessionToken, DOB).ok
      );
      Assert.isTrue(
        AlumniAppController.completeFirstRun(
            s.sessionToken,
            denverToday().addDays(-100),
            true,
            'Text'
          )
          .ok
      );
      r = AlumniAppController.submitCheckIn(
        s.sessionToken,
        'Struggling',
        'High',
        'note',
        true
      );
      h = AlumniAppController.getHome(s.sessionToken);
    }
    Assert.isTrue(r.ok);
    Assert.isTrue(r.showSupport);
    Assert.isTrue(h.ok);
    Assert.isTrue(h.checkedInToday);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Alumni_Check_In__c WHERE Alumni__c = :a.Id]
    );
    Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
  }

  // ---------- fix round 1: reliable routing, follow-up tasks, first-run minors ----------

  private static final String FOLLOW_UP_SUBJECT = 'Alumni app follow-up requested';

  /** Creates an active user (setup DML isolated in runAs to avoid mixed DML). */
  private static User makeUser(String tag) {
    User u = new User(
      ProfileId = UserInfo.getProfileId(),
      LastName = 'Alumni' + tag,
      Alias = ('al' + tag).left(8),
      Email = 'alumni.app.' + tag + '@example.invalid',
      Username = 'alumni.app.' +
        tag +
        '.' +
        System.currentTimeMillis() +
        '@example.invalid',
      TimeZoneSidKey = 'America/Denver',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert u;
    }
    return u;
  }

  private static void deactivate(Id userId) {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = userId, IsActive = false);
    }
  }

  /** Alumnus whose coordinator AND record owner is a user that is then deactivated. */
  private static Alumni__c alumnusWithInactiveCoordinatorAndOwner() {
    User gone = makeUser('gone');
    Alumni__c a = new Alumni__c(
      Alumni_First_Name__c = 'Riley',
      Patient_DOB__c = DOB,
      Alumni_Coordinator__c = gone.Id,
      OwnerId = gone.Id
    );
    insert a;
    deactivate(gone.Id);
    return a;
  }

  @IsTest
  static void submitCheckIn_noActiveCoordinatorOwnerOrSetting_flagsRecordAndStillShowsSupport() {
    AlumniAppController.setAlertOwnerForTest(null);
    Alumni__c a = alumnusWithInactiveCoordinatorAndOwner();
    String session = signIn(a);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Struggling',
      'High',
      null,
      false
    );

    Assert.isTrue(r.ok, 'check-in saved');
    Assert.isTrue(r.showSupport);
    Assert.areEqual(0, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
    Assert.isTrue(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c,
      'staff flag set'
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_ALERT_UNROUTED'));
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Alumni_Check_In__c WHERE Alumni__c = :a.Id]
    );
  }

  @IsTest
  static void submitCheckIn_usesConfiguredAlertOwnerWhenCoordinatorAndOwnerInactive() {
    Id onCall = otherActiveUserId();
    AlumniAppController.setAlertOwnerForTest(onCall);
    Alumni__c a = alumnusWithInactiveCoordinatorAndOwner();
    String session = signIn(a);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Need support',
      'None',
      null,
      false
    );

    Assert.isTrue(r.showSupport);
    Task t = [SELECT OwnerId, Priority, Subject FROM Task WHERE WhatId = :a.Id];
    Assert.areEqual(onCall, t.OwnerId);
    Assert.areEqual('High', t.Priority);
    Assert.areEqual(TASK_SUBJECT, t.Subject);
    Assert.isFalse(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c
    );
  }

  @IsTest
  static void submitCheckIn_taskInsertFailureRetriesWithConfiguredOwner() {
    Id onCall = otherActiveUserId();
    AlumniAppController.setAlertOwnerForTest(onCall);
    Alumni__c a = makeAlumnus('Riley', null); // owner = running user
    String session = signIn(a);
    AlumniAppController.forcedTaskFailures = 1;

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Struggling',
      'None',
      null,
      false
    );

    Assert.isTrue(r.ok);
    Task t = [SELECT OwnerId FROM Task WHERE WhatId = :a.Id];
    Assert.areEqual(
      onCall,
      t.OwnerId,
      'retried once with the configured owner'
    );
    Assert.isFalse(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c
    );
  }

  @IsTest
  static void submitCheckIn_taskInsertFailsEverywhere_auditsAlertFailedAndFlags() {
    AlumniAppController.setAlertOwnerForTest(otherActiveUserId());
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    AlumniAppController.forcedTaskFailures = 2;

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Struggling',
      'None',
      'note',
      false
    );

    Assert.isTrue(r.ok, 'check-in kept');
    Assert.isTrue(r.showSupport);
    Assert.areEqual(0, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
    Assert.areEqual(1, auditCount('ALUMNI_APP_ALERT_FAILED'));
    Assert.isTrue(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c
    );
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Alumni_Check_In__c WHERE Alumni__c = :a.Id]
    );
  }

  @IsTest
  static void submitCheckIn_unexpectedErrorRollsBackAndReturnsNeutralResult() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    AlumniAppController.forceUnexpectedError = true;

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Struggling',
      'High',
      null,
      false
    );

    Assert.isFalse(r.ok);
    Assert.areEqual(AlumniAppController.SESSION_ERROR, r.error);
    Assert.isTrue(r.showSupport, 'crisis info still shown');
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_Check_In__c],
      'partial writes rolled back'
    );
    Assert.areEqual(0, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
    Assert.areEqual(1, auditCount('ALUMNI_APP_CONTROLLER_ERROR'));
    App_Audit_Event__c err = [
      SELECT Metadata_JSON__c
      FROM App_Audit_Event__c
      WHERE Event_Type__c = 'ALUMNI_APP_CONTROLLER_ERROR'
      WITH SYSTEM_MODE
    ];
    Assert.isTrue(
      err.Metadata_JSON__c.contains(String.valueOf(a.Id)),
      'token-resolved alumni Id in the audit: ' + err.Metadata_JSON__c
    );
    Assert.isTrue(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c,
      'concerning answers still reach staff after the rollback'
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_ALERT_UNROUTED'));
  }

  @IsTest
  static void submitCheckIn_unexpectedErrorOnCalmDayDoesNotFlag() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    AlumniAppController.forceUnexpectedError = true;

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Good',
      'None',
      null,
      false
    );

    Assert.isFalse(r.ok);
    Assert.areEqual(AlumniAppController.SESSION_ERROR, r.error);
    Assert.isFalse(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c
    );
    Assert.areEqual(0, auditCount('ALUMNI_APP_ALERT_UNROUTED'));
  }

  @IsTest
  static void getHome_unexpectedErrorReturnsNeutralResult() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    AlumniAppController.forceUnexpectedError = true;

    AlumniAppController.HomeData h = AlumniAppController.getHome(session);

    Assert.isFalse(h.ok);
    Assert.areEqual(
      JSON.serialize(new AlumniAppController.HomeData()),
      JSON.serialize(h)
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_CONTROLLER_ERROR'));
  }

  @IsTest
  static void submitCheckIn_calmDayWithFollowUpCreatesNormalTask() {
    Id coordinator = otherActiveUserId();
    Alumni__c a = makeAlumnus('Riley', coordinator);
    String session = signIn(a);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Good',
      'None',
      'call me',
      true
    );
    AlumniAppController.submitCheckIn(session, 'Great', 'None', null, true);

    Assert.isTrue(r.ok);
    Assert.isFalse(r.showSupport);
    Task t = [
      SELECT OwnerId, Priority, Subject, Description, ActivityDate
      FROM Task
      WHERE WhatId = :a.Id
    ];
    Assert.areEqual(coordinator, t.OwnerId);
    Assert.areEqual('Normal', t.Priority);
    Assert.areEqual(FOLLOW_UP_SUBJECT, t.Subject);
    Assert.isNull(t.Description);
    Assert.areEqual(denverToday(), t.ActivityDate);
  }

  @IsTest
  static void submitCheckIn_followUpWithNoOwnerFlagsRecord() {
    AlumniAppController.setAlertOwnerForTest(null);
    Alumni__c a = alumnusWithInactiveCoordinatorAndOwner();
    String session = signIn(a);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Okay',
      'None',
      null,
      true
    );

    Assert.isTrue(r.ok);
    Assert.isTrue(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c
    );
  }

  @IsTest
  static void alertTasks_requestAssignmentEmail() {
    Database.DMLOptions o = AlumniAppController.alertDmlOptions();
    Assert.isTrue(o.EmailHeader.triggerUserEmail);
  }

  @IsTest
  static void completeFirstRun_keepsOriginalConsentDate() {
    Alumni__c a = makeAlumnus('Riley', null);
    Datetime original = Datetime.newInstanceGmt(2026, 1, 5, 12, 0, 0);
    update new Alumni__c(Id = a.Id, App_Consent_Date__c = original);
    String session = signIn(a);

    Assert.isTrue(
      AlumniAppController.completeFirstRun(session, null, true, 'Email').ok
    );
    Assert.areEqual(
      original,
      [SELECT App_Consent_Date__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Consent_Date__c
    );
  }

  @IsTest
  static void completeFirstRun_textReminderStoredAsNoneWhenSmsOptedOut() {
    Alumni__c a = makeAlumnus('Riley', null);
    update new Alumni__c(Id = a.Id, SMS_Opt_Out__c = true);
    String session = signIn(a);

    Assert.isTrue(
      AlumniAppController.completeFirstRun(session, null, true, 'Text').ok
    );
    Assert.areEqual(
      'None',
      [SELECT App_Reminder_Preference__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Reminder_Preference__c
    );
  }

  // ---------- final review fixes: same-day merge ----------

  private static Alumni_Check_In__c todayRow(Id alumniId) {
    return [
      SELECT Mood__c, Cravings__c, Note__c, Wants_Follow_Up__c
      FROM Alumni_Check_In__c
      WHERE Alumni__c = :alumniId
    ];
  }

  @IsTest
  static void submitCheckIn_sameDayKeepsMoreSevereAnswersAndFollowUp() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.submitCheckIn(
      session,
      'Struggling',
      'High',
      'hard morning',
      true
    );
    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Great',
      'None',
      null,
      false
    );

    Assert.isTrue(r.ok);
    Assert.isFalse(r.showSupport, 'support follows the answers just given');
    Alumni_Check_In__c row = todayRow(a.Id);
    Assert.areEqual('Struggling', row.Mood__c);
    Assert.areEqual('High', row.Cravings__c);
    Assert.areEqual('hard morning', row.Note__c, 'blank note keeps the old');
    Assert.isTrue(row.Wants_Follow_Up__c, 'follow-up request kept');
    Assert.areEqual(
      'Struggling',
      [SELECT Last_Check_In_Mood__c FROM Alumni__c WHERE Id = :a.Id]
      .Last_Check_In_Mood__c,
      'roll-up follows the kept mood'
    );
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Task WHERE WhatId = :a.Id],
      'no second alert'
    );

    // A later, worse answer replaces the kept one.
    AlumniAppController.submitCheckIn(
      session,
      'Need support',
      'Moderate',
      null,
      false
    );
    row = todayRow(a.Id);
    Assert.areEqual('Need support', row.Mood__c);
    Assert.areEqual('High', row.Cravings__c);
    Assert.areEqual(
      'Need support',
      [SELECT Last_Check_In_Mood__c FROM Alumni__c WHERE Id = :a.Id]
      .Last_Check_In_Mood__c
    );
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Task WHERE WhatId = :a.Id],
      'alert still deduped per day'
    );
  }

  @IsTest
  static void submitCheckIn_sameDayAppendsNoteWithinLimit() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    String first = 'a'.repeat(1990);

    AlumniAppController.submitCheckIn(session, 'Okay', 'None', first, false);
    AlumniAppController.submitCheckIn(
      session,
      'Okay',
      'None',
      'second <b>plain</b>',
      false
    );
    AlumniAppController.submitCheckIn(
      session,
      'Okay',
      'None',
      'second <b>plain</b>',
      false
    );

    String note = todayRow(a.Id).Note__c;
    Assert.areEqual(AlumniAppController.NOTE_MAX, note.length(), 'capped');
    Assert.isTrue(note.startsWith(first), 'earlier note kept whole');
    Assert.isTrue(note.substring(1990).startsWith('\nUpdate '), note);
  }

  @IsTest
  static void appendNote_andMoreSevere_rules() {
    Datetime at = Datetime.newInstanceGmt(2026, 12, 16, 22, 5, 0); // 3:05 PM MT
    Assert.areEqual(
      'one\nUpdate 3:05 PM MT: two',
      AlumniAppController.appendNote('one', 'two', at)
    );
    Assert.areEqual('one', AlumniAppController.appendNote('one', null, at));
    Assert.areEqual('two', AlumniAppController.appendNote(null, 'two', at));
    Assert.areEqual(
      'one\nUpdate 3:05 PM MT: two',
      AlumniAppController.appendNote('one\nUpdate 3:05 PM MT: two', 'two', at),
      'a retried note is not appended twice'
    );
    List<String> moods = new List<String>{
      'Great',
      'Good',
      'Okay',
      'Struggling',
      'Need support'
    };
    Assert.areEqual(
      'Need support',
      AlumniAppController.moreSevere('Need support', 'Struggling', moods)
    );
    Assert.areEqual(
      'Okay',
      AlumniAppController.moreSevere('Good', 'Okay', moods)
    );
    Assert.areEqual(
      'Good',
      AlumniAppController.moreSevere(null, 'Good', moods)
    );
  }

  // ---------- final review fixes: SESSION_INVALID vs UNAVAILABLE ----------

  @IsTest
  static void sessionInvalid_isReturnedOnlyForSessionFailuresAndLooksTheSame() {
    Alumni__c a = makeAlumnus('Riley', null);
    String verified = signIn(a);
    Alumni__c b = makeAlumnus('Jordan', null);
    String unverified = redeemOnly(b);
    Alumni__c c = makeAlumnus('Casey', null);
    String revokedStatus = signIn(c);
    update new Alumni__c(Id = c.Id, App_Status__c = 'Revoked');
    Alumni__c d = makeAlumnus('Drew', null);
    String expired = signIn(d);
    update new Alumni_App_Session__c(
      Id = [SELECT Id FROM Alumni_App_Session__c WHERE Alumni__c = :d.Id]
      .Id,
      Expires_At__c = System.now().addMinutes(-1)
    );

    Set<String> homeShapes = new Set<String>();
    Set<String> checkInShapes = new Set<String>();
    Set<String> actionShapes = new Set<String>();
    for (
      String t : new List<String>{
        'unknown',
        null,
        unverified,
        revokedStatus,
        expired
      }
    ) {
      homeShapes.add(JSON.serialize(AlumniAppController.getHome(t)));
      checkInShapes.add(
        JSON.serialize(
          AlumniAppController.submitCheckIn(t, 'Good', 'None', null, false)
        )
      );
      actionShapes.add(
        JSON.serialize(AlumniAppController.updateSobrietyDate(t, denverToday()))
      );
      actionShapes.add(
        JSON.serialize(
          AlumniAppController.completeFirstRun(t, null, true, 'None')
        )
      );
    }
    Assert.areEqual(1, homeShapes.size(), String.valueOf(homeShapes));
    Assert.areEqual(1, checkInShapes.size(), String.valueOf(checkInShapes));
    Assert.areEqual(1, actionShapes.size(), String.valueOf(actionShapes));
    Assert.isTrue(
      new List<String>(homeShapes)[0].contains('SESSION_INVALID'),
      String.valueOf(homeShapes)
    );
    Assert.isTrue(
      new List<String>(actionShapes)[0].contains('SESSION_INVALID'),
      String.valueOf(actionShapes)
    );
    Assert.areEqual(
      'Revoked',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :c.Id].App_Status__c,
      'staff-set Revoked never overwritten'
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_Check_In__c],
      'nothing saved for invalid sessions'
    );

    // The valid session sees UNAVAILABLE (retry) for a refused input, not SESSION_INVALID.
    Assert.areEqual(
      AlumniAppController.SESSION_ERROR,
      AlumniAppController.updateSobrietyDate(verified, null).error
    );
    Assert.areEqual(
      AlumniAppController.SESSION_ERROR,
      AlumniAppController.completeFirstRun(verified, null, false, 'None').error
    );
  }

  @IsTest
  static void unexpectedError_returnsUnavailableNotSessionInvalid() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    AlumniAppController.forceUnexpectedError = true;

    Assert.areEqual(
      AlumniAppController.SESSION_ERROR,
      AlumniAppController.getHome(session).error
    );
  }

  @IsTest
  static void confirmIdentity_distinguishesExpiredSessionFromWrongDate() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = redeemOnly(a);

    AlumniAppController.ActionResult wrong = AlumniAppController.confirmIdentity(
      session,
      DOB.addDays(1)
    );
    AlumniAppController.ActionResult unknown = AlumniAppController.confirmIdentity(
      'unknown',
      DOB
    );
    update new Alumni__c(Id = a.Id, App_Status__c = 'Revoked');
    AlumniAppController.ActionResult revoked = AlumniAppController.confirmIdentity(
      session,
      DOB
    );

    Assert.isFalse(wrong.ok);
    Assert.areEqual(AlumniAppController.NOT_CONFIRMED, wrong.error);
    Assert.areEqual(AlumniAppController.SESSION_INVALID, unknown.error);
    Assert.areEqual(
      JSON.serialize(unknown),
      JSON.serialize(revoked),
      'revoked looks like an unknown session'
    );
    Assert.areEqual(
      'Revoked',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
  }

  // ---------- check-in KPI stats ----------

  /** Synthetic past check-ins, one per day, N days before the Denver today. */
  private static void seedCheckIns(Id alumniId, List<Integer> daysAgo) {
    Date today = denverToday();
    List<Alumni_Check_In__c> rows = new List<Alumni_Check_In__c>();
    for (Integer n : daysAgo) {
      Date d = today.addDays(-n);
      rows.add(
        new Alumni_Check_In__c(
          Alumni__c = alumniId,
          Alumni_Day_Key__c = AlumniAppController.dayKey(alumniId, d),
          Check_In_Date__c = d,
          Mood__c = 'Good',
          Cravings__c = 'None'
        )
      );
    }
    insert rows;
  }

  @IsTest
  static void checkInStats_countsDaysInWindowWithDay29InAndDay30Out() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    // 1 and 2 days ago extend today's streak; 29 is the window's oldest day; 30, 45 and
    // tomorrow (-1) are outside it.
    seedCheckIns(a.Id, new List<Integer>{ 1, 2, 29, 30, 45, -1 });

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Good',
      'None',
      null,
      false
    );

    Assert.isTrue(r.ok);
    Assert.isNotNull(r.stats, 'stats on a saved check-in');
    Assert.areEqual(4, r.stats.completedLast30, 'today, 1, 2 and 29 days ago');
    Assert.areEqual(30, r.stats.windowDays);
    Assert.areEqual(3, r.stats.streakDays, 'today, yesterday, 2 days ago');

    AlumniAppController.HomeData h = AlumniAppController.getHome(session);
    Assert.isTrue(h.ok);
    Assert.areEqual(4, h.stats.completedLast30);
    Assert.areEqual(3, h.stats.streakDays);
  }

  @IsTest
  static void checkInStats_streakEndingYesterdayCountsBeforeTodaysCheckIn() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    seedCheckIns(a.Id, new List<Integer>{ 1, 2, 3, 10 });

    AlumniAppController.HomeData h = AlumniAppController.getHome(session);

    Assert.isTrue(h.ok);
    Assert.isFalse(h.checkedInToday);
    Assert.areEqual(4, h.stats.completedLast30);
    Assert.areEqual(3, h.stats.streakDays, 'yesterday back to 3 days ago');
  }

  @IsTest
  static void checkInStats_brokenStreakIsZeroAndNoCheckInsIsZero() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.HomeData empty = AlumniAppController.getHome(session);
    Assert.areEqual(0, empty.stats.completedLast30);
    Assert.areEqual(0, empty.stats.streakDays);
    Assert.areEqual(30, empty.stats.windowDays);

    seedCheckIns(a.Id, new List<Integer>{ 2, 3, 4 });
    AlumniAppController.HomeData broken = AlumniAppController.getHome(session);
    Assert.areEqual(3, broken.stats.completedLast30);
    Assert.areEqual(
      0,
      broken.stats.streakDays,
      'no check-in today or yesterday'
    );

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Okay',
      'Mild',
      null,
      false
    );
    Assert.areEqual(4, r.stats.completedLast30);
    Assert.areEqual(1, r.stats.streakDays, 'a new streak starts today');
  }

  @IsTest
  static void checkInStats_sameDayResubmitIsCountedOnce() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);
    seedCheckIns(a.Id, new List<Integer>{ 1 });

    AlumniAppController.CheckInResult first = AlumniAppController.submitCheckIn(
      session,
      'Good',
      'None',
      null,
      false
    );
    AlumniAppController.CheckInResult second = AlumniAppController.submitCheckIn(
      session,
      'Okay',
      'Mild',
      'Later today',
      false
    );

    Assert.areEqual(2, first.stats.completedLast30);
    Assert.isTrue(second.ok);
    Assert.isNotNull(second.stats, 'stats after the same-day update');
    Assert.areEqual(2, second.stats.completedLast30);
    Assert.areEqual(2, second.stats.streakDays);
  }

  @IsTest
  static void checkInStats_onlyCountTheTokenResolvedAlumnus() {
    Alumni__c mine = makeAlumnus('Riley', null);
    Alumni__c other = makeAlumnus('Sam', null);
    String session = signIn(mine);
    seedCheckIns(other.Id, new List<Integer>{ 0, 1, 2, 3, 4, 5 });

    AlumniAppController.HomeData h = AlumniAppController.getHome(session);
    Assert.areEqual(0, h.stats.completedLast30);
    Assert.areEqual(0, h.stats.streakDays);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Good',
      'None',
      null,
      false
    );
    Assert.areEqual(1, r.stats.completedLast30);
    Assert.areEqual(1, r.stats.streakDays);
  }

  @IsTest
  static void checkInStats_failureNeverBreaksTheCheckInOrAlert() {
    Id coordinator = otherActiveUserId();
    Alumni__c a = makeAlumnus('Riley', coordinator);
    String session = signIn(a);
    AlumniAppController.forceStatsFailure = true;

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Struggling',
      'High',
      'Hard day',
      false
    );

    Assert.isTrue(r.ok, 'check-in still saved');
    Assert.isNull(r.error);
    Assert.isTrue(r.showSupport, 'crisis info still shown');
    Assert.isNull(r.stats, 'no stats when the stats query fails');
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Alumni_Check_In__c WHERE Alumni__c = :a.Id]
    );
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Task
        WHERE
          WhatId = :a.Id
          AND Subject = :TASK_SUBJECT
          AND Priority = 'High'
          AND OwnerId = :coordinator
      ],
      'alert Task still raised'
    );
    Assert.areEqual(0, auditCount('ALUMNI_APP_CONTROLLER_ERROR'));

    AlumniAppController.HomeData h = AlumniAppController.getHome(session);
    Assert.isTrue(h.ok, 'Home still loads');
    Assert.isTrue(h.checkedInToday);
    Assert.isNull(h.stats);
  }

  @IsTest
  static void checkInStats_carryOnlyCountsNoMoodOrNote() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Need support',
      'High',
      'Private note zq7',
      true
    );

    String payload = JSON.serialize(r.stats);
    Map<String, Object> fields = (Map<String, Object>) JSON.deserializeUntyped(
      payload
    );
    Assert.areEqual(
      new Set<String>{ 'completedLast30', 'windowDays', 'streakDays' },
      fields.keySet(),
      'aggregate counts only: ' + payload
    );
    for (String phi : new List<String>{ 'Need support', 'High', 'zq7' }) {
      Assert.isFalse(payload.contains(phi), 'no answers in stats: ' + payload);
    }
    String home = JSON.serialize(AlumniAppController.getHome(session).stats);
    Assert.isFalse(home.contains('zq7'));
    Assert.isFalse(home.contains('Need support'));
  }

  @IsTest
  static void checkInStats_absentFromFailedResults() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    Assert.isNull(AlumniAppController.getHome('unknown').stats);
    Assert.isNull(
      AlumniAppController.submitCheckIn(
          session,
          'Ecstatic',
          'None',
          null,
          false
        )
        .stats,
      'refused input carries no stats'
    );
  }

  // ---------- Just for today reading ----------

  private static Alumni_Daily_Reading__mdt reading(
    String name,
    Boolean active
  ) {
    return new Alumni_Daily_Reading__mdt(
      DeveloperName = name,
      Title__c = 'Title ' + name,
      Body__c = 'Just for today, body ' + name + '.',
      Active__c = active
    );
  }

  /** Three active test readings in shuffled order (selection must sort by DeveloperName). */
  private static void useThreeReadings() {
    AlumniAppController.readingsForTest = new List<Alumni_Daily_Reading__mdt>{
      reading('Reading_C', true),
      reading('Reading_A', true),
      reading('Reading_B', true)
    };
  }

  @IsTest
  static void dailyReading_isDeterministicAndRotatesByDenverDate() {
    useThreeReadings();
    Date epoch = Date.newInstance(2020, 1, 1);
    // Index = days since 2020-01-01 mod 3, over DeveloperName order A, B, C.
    Assert.areEqual(
      'Reading_A',
      AlumniAppController.dailyReading(epoch).DeveloperName
    );
    Assert.areEqual(
      'Reading_B',
      AlumniAppController.dailyReading(epoch.addDays(1)).DeveloperName
    );
    Assert.areEqual(
      'Reading_C',
      AlumniAppController.dailyReading(epoch.addDays(2)).DeveloperName
    );
    Assert.areEqual(
      'Reading_A',
      AlumniAppController.dailyReading(epoch.addDays(3)).DeveloperName,
      'wraps after the last reading'
    );
    Date d = Date.newInstance(2026, 12, 17);
    Integer expected = Math.mod(epoch.daysBetween(d), 3);
    String first = AlumniAppController.dailyReading(d).DeveloperName;
    Assert.areEqual(
      new List<String>{ 'Reading_A', 'Reading_B', 'Reading_C' }[expected],
      first
    );
    Assert.areEqual(
      first,
      AlumniAppController.dailyReading(d).DeveloperName,
      'same date, same reading'
    );
    Assert.areEqual(
      'Title ' + first,
      AlumniAppController.dailyReading(d).Title__c
    );
  }

  @IsTest
  static void dailyReading_skipsInactiveAndIsNullWhenNoneActive() {
    AlumniAppController.readingsForTest = new List<Alumni_Daily_Reading__mdt>{
      reading('Reading_A', true),
      reading('Reading_B', false),
      reading('Reading_C', true)
    };
    Date epoch = Date.newInstance(2020, 1, 1);
    Set<String> seen = new Set<String>();
    for (Integer i = 0; i < 4; i++) {
      seen.add(
        AlumniAppController.dailyReading(epoch.addDays(i)).DeveloperName
      );
    }
    Assert.areEqual(new Set<String>{ 'Reading_A', 'Reading_C' }, seen);
    Assert.areEqual(
      'Reading_C',
      AlumniAppController.dailyReading(epoch.addDays(1)).DeveloperName,
      'inactive B is out of the rotation'
    );

    AlumniAppController.readingsForTest = new List<Alumni_Daily_Reading__mdt>{
      reading('Reading_A', false),
      reading('Reading_B', false)
    };
    Assert.isNull(AlumniAppController.dailyReading(epoch));
    AlumniAppController.readingsForTest = new List<Alumni_Daily_Reading__mdt>();
    Assert.isNull(AlumniAppController.dailyReading(epoch));
  }

  @IsTest
  static void dailyReading_sameAllDayAndChangesAtDenverMidnight() {
    useThreeReadings();
    // 2026-12-17 00:00 in Denver (MST, UTC-7) is 07:00 UTC.
    Datetime lastSecondOf16 = Datetime.newInstanceGmt(2026, 12, 17, 6, 59, 59);
    Datetime midnight17 = Datetime.newInstanceGmt(2026, 12, 17, 7, 0, 0);
    Datetime lateOn17 = Datetime.newInstanceGmt(2026, 12, 18, 6, 59, 59);
    Datetime midnight18 = Datetime.newInstanceGmt(2026, 12, 18, 7, 0, 0);
    Assert.areEqual(
      Date.newInstance(2026, 12, 16),
      AlumniAppController.denverDate(lastSecondOf16)
    );
    Assert.areEqual(
      Date.newInstance(2026, 12, 17),
      AlumniAppController.denverDate(midnight17)
    );
    Assert.areEqual(
      Date.newInstance(2026, 12, 17),
      AlumniAppController.denverDate(lateOn17)
    );
    String before = AlumniAppController.dailyReading(
        AlumniAppController.denverDate(lastSecondOf16)
      )
      .DeveloperName;
    String start17 = AlumniAppController.dailyReading(
        AlumniAppController.denverDate(midnight17)
      )
      .DeveloperName;
    String end17 = AlumniAppController.dailyReading(
        AlumniAppController.denverDate(lateOn17)
      )
      .DeveloperName;
    String start18 = AlumniAppController.dailyReading(
        AlumniAppController.denverDate(midnight18)
      )
      .DeveloperName;
    Assert.areNotEqual(before, start17, 'changes at Denver midnight');
    Assert.areEqual(start17, end17, 'same reading all Denver day');
    Assert.areNotEqual(end17, start18, 'changes at the next Denver midnight');
  }

  @IsTest
  static void getHome_carriesTodaysReading() {
    useThreeReadings();
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.HomeData h = AlumniAppController.getHome(session);

    Date today = denverToday();
    Alumni_Daily_Reading__mdt expected = AlumniAppController.dailyReading(
      today
    );
    Assert.isTrue(h.ok);
    Assert.areEqual(expected.Title__c, h.readingTitle);
    Assert.areEqual(expected.Body__c, h.readingBody);
    Assert.areEqual(today, h.readingDate);

    AlumniAppController.readingsForTest = new List<Alumni_Daily_Reading__mdt>();
    AlumniAppController.HomeData none = AlumniAppController.getHome(session);
    Assert.isTrue(none.ok, 'Home loads without a reading');
    Assert.isNull(none.readingTitle);
    Assert.isNull(none.readingBody);
    Assert.isNull(none.readingDate);
    Assert.isNull(AlumniAppController.getHome('unknown').readingTitle);
  }

  @IsTest
  static void dailyReading_deployedReadingsFitWhatGetAllReturns() {
    // getAll() returns at most 255 characters of a long text field: keep every body within it.
    for (Alumni_Daily_Reading__mdt r : [
      SELECT DeveloperName, Title__c, Body__c, Active__c
      FROM Alumni_Daily_Reading__mdt
    ]) {
      Assert.isTrue(
        r.Body__c == null || r.Body__c.length() <= 255,
        r.DeveloperName + ' body is over 255 characters'
      );
    }
  }

  // ---------- recovery days on the check-in result ----------

  @IsTest
  static void submitCheckIn_returnsRecoveryDaysLikeHome() {
    Alumni__c a = makeAlumnus('Riley', null);
    String session = signIn(a);

    AlumniAppController.CheckInResult none = AlumniAppController.submitCheckIn(
      session,
      'Good',
      'None',
      null,
      false
    );
    Assert.isTrue(none.ok);
    Assert.isNull(none.daysSober, 'no sobriety date, no days');
    Assert.isNull(none.daysToNextMilestone);
    Assert.isNull(none.nextMilestoneLabel);

    update new Alumni__c(
      Id = a.Id,
      App_Sobriety_Date__c = denverToday().addDays(-100)
    );
    AlumniAppController.CheckInResult r = AlumniAppController.submitCheckIn(
      session,
      'Good',
      'None',
      null,
      false
    );
    AlumniAppController.HomeData h = AlumniAppController.getHome(session);
    Assert.areEqual(100, r.daysSober);
    Assert.areEqual(80, r.daysToNextMilestone);
    Assert.areEqual('6 months', r.nextMilestoneLabel);
    Assert.areEqual(h.daysSober, r.daysSober);
    Assert.areEqual(h.daysToNextMilestone, r.daysToNextMilestone);
    Assert.areEqual(h.nextMilestoneLabel, r.nextMilestoneLabel);

    AlumniAppController.CheckInResult refused = AlumniAppController.submitCheckIn(
      session,
      'Ecstatic',
      'None',
      null,
      false
    );
    Assert.isFalse(refused.ok);
    Assert.isNull(refused.daysSober, 'failed results carry no days');
  }
}
