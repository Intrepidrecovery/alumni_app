/**
 * Task 9: end-to-end journey for the Intrepid Connect alumni app, at the Apex level.
 *
 * The site is unpublished, so no browser or phone can be driven. Instead every alumnus-facing
 * step calls the real @AuraEnabled methods of AlumniAppController AS THE REAL GUEST USER of
 * the Intrepid Connect site (Site Intrepid_Connect1), exactly as the LWCs would. Staff steps
 * (creating the invite) run as the test's own user. Invites use the Manual channel, so no SMS
 * or email is ever sent; Apex tests also never deliver email. Each journey also asserts that
 * no Messaging email call was made and no AlumniCtmSmsJob was queued. (Alumni_App_Setting__mdt
 * Default.Sms_Enabled__c is false in sbx; the test does not depend on it because Manual never sends.)
 *
 * Org requirements: the Intrepid Connect site (Site.Name Intrepid_Connect1) with an active guest
 * user, and one free Salesforce licence seat (setup creates two standard users with the running
 * user's profile, one of which is deactivated).
 *
 * Three synthetic alumni (fake names, fake DOBs, non-routable contact data):
 *   1. coordinator set (active user)       -> sign-in journey, Struggling/High alert to coordinator
 *   2. no coordinator, owner = running user -> alert to record owner; staff sobriety date on Home
 *   3. coordinator and owner inactive       -> lockout; re-invite; alert to configured owner,
 *                                              then (separately) unrouted flag
 */
@IsTest
private class AlumniAppEndToEndTest {
  private static final String SITE_NAME = 'Intrepid_Connect1';
  private static final Date DOB_1 = Date.newInstance(1991, 3, 7);
  private static final Date DOB_2 = Date.newInstance(1988, 11, 23);
  private static final Date DOB_3 = Date.newInstance(1995, 6, 30);
  private static final String NAME_1 = 'ZZ Test Alumni 1';
  private static final String NAME_2 = 'ZZ Test Alumni 2';
  private static final String NAME_3 = 'ZZ Test Alumni 3';

  // ---------- setup ----------

  @TestSetup
  static void setup() {
    User coordinator = makeUser('e2ecoord');
    User gone = makeUser('e2egone');
    List<Alumni__c> rows = new List<Alumni__c>{
      new Alumni__c(
        Alumni_First_Name__c = NAME_1,
        Alumni_Last_Name__c = 'Synthetic',
        Patient_DOB__c = DOB_1,
        Phone_Number__c = '555-010-0101',
        Alumni_Email__c = 'zz.test.alumni1@example.invalid',
        Alumni_Coordinator__c = coordinator.Id
      ),
      new Alumni__c(
        Alumni_First_Name__c = NAME_2,
        Alumni_Last_Name__c = 'Synthetic',
        Patient_DOB__c = DOB_2,
        Phone_Number__c = '555-010-0102',
        Alumni_Email__c = 'zz.test.alumni2@example.invalid',
        Sobriety_Date__c = denverToday().addDays(-45)
      ),
      new Alumni__c(
        Alumni_First_Name__c = NAME_3,
        Alumni_Last_Name__c = 'Synthetic',
        Patient_DOB__c = DOB_3,
        Phone_Number__c = '555-010-0103',
        Alumni_Email__c = 'zz.test.alumni3@example.invalid',
        Alumni_Coordinator__c = gone.Id,
        OwnerId = gone.Id
      )
    };
    insert rows;
    System.runAs(new User(Id = UserInfo.getUserId())) {
      update new User(Id = gone.Id, IsActive = false);
    }
  }

  private static User makeUser(String tag) {
    User u = new User(
      ProfileId = UserInfo.getProfileId(),
      LastName = 'ZZ E2E ' + tag,
      Alias = tag.left(8),
      Email = tag + '@example.invalid',
      Username = tag + '.' + System.currentTimeMillis() + '@example.invalid',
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

  private static Alumni__c alumnus(String firstName) {
    return [
      SELECT Id, OwnerId, Alumni_Coordinator__c
      FROM Alumni__c
      WHERE Alumni_First_Name__c = :firstName
    ];
  }

  /** The real guest user of the Intrepid Connect LWR site. */
  private static User guest() {
    List<Site> sites = [
      SELECT GuestUserId
      FROM Site
      WHERE Name = :SITE_NAME
      LIMIT 1
    ];
    Assert.isFalse(
      sites.isEmpty() || sites[0].GuestUserId == null,
      'Expected the Intrepid Connect site (' + SITE_NAME + ') with a guest user'
    );
    User g = [
      SELECT Id, UserType, IsActive
      FROM User
      WHERE Id = :sites[0].GuestUserId
    ];
    Assert.areEqual('Guest', g.UserType);
    Assert.isTrue(g.IsActive);
    return g;
  }

  private static Date denverToday() {
    return Date.valueOf(System.now().format('yyyy-MM-dd', 'America/Denver'));
  }

  /** Audit event types written for one alumnus, in insertion order. */
  private static List<String> auditTypes(Id alumniId) {
    List<String> types = new List<String>();
    for (App_Audit_Event__c e : [
      SELECT Event_Type__c, Metadata_JSON__c
      FROM App_Audit_Event__c
      WITH SYSTEM_MODE
      ORDER BY CreatedDate, Id
    ]) {
      Map<String, Object> meta = (Map<String, Object>) JSON.deserializeUntyped(
        e.Metadata_JSON__c
      );
      if (String.valueOf(alumniId) == (String) meta.get('alumniId')) {
        types.add(e.Event_Type__c);
      }
    }
    return types;
  }

  private static Integer countOf(List<String> types, String type) {
    Integer n = 0;
    for (String t : types) {
      if (t == type) {
        n++;
      }
    }
    return n;
  }

  private static String computeStatus(Id alumniId) {
    Alumni__c r = [
      SELECT App_Status__c, Last_App_Login__c, App_Last_Check_In__c
      FROM Alumni__c
      WHERE Id = :alumniId
    ];
    Flow.Interview f = Flow.Interview.createInterview(
      'Alumni_App_Status_Compute',
      new Map<String, Object>{
        'inCurrentStatus' => r.App_Status__c,
        'inLastLogin' => r.Last_App_Login__c,
        'inLastCheckIn' => r.App_Last_Check_In__c
      }
    );
    f.start();
    return (String) f.getVariableValue('outStatus');
  }

  /**
   * No audit row (any text field) contains any of the given secrets: raw link tokens, session
   * tokens, or dates of birth / submitted dates in ISO (yyyy-MM-dd) and locale (Date.format()) form.
   */
  private static void assertNoSecretsInAudit(
    List<String> tokens,
    List<Date> dates
  ) {
    List<String> secrets = new List<String>();
    for (String t : tokens) {
      Assert.isFalse(String.isBlank(t), 'secret to check is blank');
      secrets.add(t);
    }
    for (Date d : dates) {
      secrets.add(String.valueOf(d));
      secrets.add(d.format());
    }
    List<App_Audit_Event__c> rows = [
      SELECT Name, Event_Type__c, Summary__c, Metadata_JSON__c, Actor_Name__c
      FROM App_Audit_Event__c
      WITH SYSTEM_MODE
    ];
    Assert.isFalse(rows.isEmpty(), 'audit rows exist to check');
    for (App_Audit_Event__c e : rows) {
      String all = String.join(
        new List<String>{
          e.Name,
          e.Event_Type__c,
          e.Summary__c,
          e.Metadata_JSON__c,
          e.Actor_Name__c
        },
        '|'
      );
      for (String secret : secrets) {
        Assert.isFalse(
          all.contains(secret),
          'audit row ' + e.Event_Type__c + ' leaks a token or date'
        );
      }
    }
  }

  /** Call just before Test.stopTest(): no email was sent in this test context. */
  private static void assertNoEmailSent() {
    Assert.areEqual(
      0,
      Limits.getEmailInvocations(),
      'no Messaging email call made'
    );
  }

  /** Call after Test.stopTest(): no SMS job was queued. */
  private static void assertNoSmsQueued() {
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM AsyncApexJob
        WHERE ApexClass.Name = 'AlumniCtmSmsJob'
      ],
      'no SMS job queued'
    );
  }

  // ---------- alumnus 1: full journey ----------

  @IsTest
  static void alumnus1_fullJourneyAsSiteGuest() {
    User g = guest();
    Alumni__c a = alumnus(NAME_1);
    Date today = denverToday();
    String link = AlumniTokenService.createInvite(a.Id, 'Manual'); // staff, nothing sent
    Alumni_Invite__c invBefore = [
      SELECT Status__c, Token_Hash__c, Expires_At__c
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areEqual('Pending', invBefore.Status__c);
    Assert.areNotEqual(link, invBefore.Token_Hash__c, 'only the hash stored');
    Assert.areEqual(
      AlumniTokenService.hash(link),
      invBefore.Token_Hash__c,
      'SHA-256 of the link token'
    );

    AlumniAppController.SessionResult redeemed;
    Boolean wrong1;
    Boolean wrong2;
    Boolean right;
    AlumniAppController.HomeData homeBeforeFirstRun;
    Boolean firstRun;
    AlumniAppController.HomeData home;
    AlumniAppController.CheckInResult checkIn;
    AlumniAppController.HomeData homeAfter;
    AlumniAppController.SessionResult reused;
    AlumniAppController.SessionResult unknown;
    AlumniAppController.CheckInResult secondCheckIn;

    Test.startTest();
    System.runAs(g) {
      redeemed = AlumniAppController.redeemLink(link);
      // Not verified yet: Home must refuse.
      homeBeforeFirstRun = AlumniAppController.getHome(redeemed.sessionToken);
      wrong1 = AlumniAppController.confirmIdentity(
          redeemed.sessionToken,
          DOB_1.addDays(1)
        )
        .ok;
      wrong2 = AlumniAppController.confirmIdentity(
          redeemed.sessionToken,
          DOB_1.addYears(-1)
        )
        .ok;
      right = AlumniAppController.confirmIdentity(redeemed.sessionToken, DOB_1)
        .ok;
      firstRun = AlumniAppController.completeFirstRun(
          redeemed.sessionToken,
          today.addDays(-100),
          true,
          'Email'
        )
        .ok;
      home = AlumniAppController.getHome(redeemed.sessionToken);
      checkIn = AlumniAppController.submitCheckIn(
        redeemed.sessionToken,
        'Struggling',
        'High',
        'ZZ synthetic note <b>not markup</b>',
        false
      );
      homeAfter = AlumniAppController.getHome(redeemed.sessionToken);
      reused = AlumniAppController.redeemLink(link);
      unknown = AlumniAppController.redeemLink('not-a-real-token');
      secondCheckIn = AlumniAppController.submitCheckIn(
        redeemed.sessionToken,
        'Okay',
        'Mild',
        null,
        false
      );
    }
    assertNoEmailSent();
    Test.stopTest();

    // (a) redeem -> wrong DOB twice -> right
    Assert.isTrue(redeemed.ok, 'redeem ok');
    Assert.isTrue(redeemed.needsIdentity);
    Assert.isTrue(redeemed.needsFirstRun);
    Assert.isFalse(homeBeforeFirstRun.ok, 'no data before identity check');
    Assert.isFalse(wrong1, 'wrong DOB 1 refused');
    Assert.isFalse(wrong2, 'wrong DOB 2 refused');
    Assert.isTrue(right, 'right DOB on third attempt accepted');
    Alumni_Invite__c inv = [
      SELECT Status__c, Failed_Attempts__c, Redeemed_At__c
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areEqual('Redeemed', inv.Status__c);
    Assert.isNotNull(inv.Redeemed_At__c);
    Assert.areEqual(2, inv.Failed_Attempts__c, 'two failures counted');

    // (b) first run
    Assert.isTrue(firstRun, 'first run saved');

    // (c) Home values
    Assert.isTrue(home.ok, 'home ok');
    Assert.areEqual(NAME_1, home.firstName);
    Assert.areEqual(100, home.daysSober, 'days sober from app date');
    Assert.areEqual(80, home.daysToNextMilestone);
    Assert.areEqual('6 months', home.nextMilestoneLabel);
    Assert.isFalse(home.checkedInToday);
    Assert.isFalse(home.needsFirstRun);
    Assert.areEqual('ZZ E2E e2ecoord', home.coordinatorName);
    Assert.areEqual(0, home.stats.completedLast30, 'guest gets KPI stats');
    Assert.areEqual(0, home.stats.streakDays);

    // (d) Struggling/High check-in -> Task to coordinator + record updates
    Assert.isTrue(checkIn.ok, 'check-in saved');
    Assert.isTrue(checkIn.showSupport, '988 / not-monitored notice shown');
    Assert.isTrue(homeAfter.checkedInToday);
    Assert.areEqual(1, checkIn.stats.completedLast30, 'KPI after check-in');
    Assert.areEqual(1, checkIn.stats.streakDays);
    Assert.areEqual(1, homeAfter.stats.completedLast30);
    List<Task> tasks = [
      SELECT OwnerId, Priority, Subject, ActivityDate, Description, IsClosed
      FROM Task
      WHERE WhatId = :a.Id
    ];
    Assert.areEqual(1, tasks.size(), 'one alert Task');
    Assert.areEqual(a.Alumni_Coordinator__c, tasks[0].OwnerId, 'coordinator');
    Assert.areEqual('High', tasks[0].Priority);
    Assert.areEqual(AlumniAppController.TASK_SUBJECT, tasks[0].Subject);
    Assert.areEqual(today, tasks[0].ActivityDate);
    Assert.isNull(tasks[0].Description, 'neutral Task, no detail');
    Alumni__c after = [
      SELECT
        App_Last_Check_In__c,
        Last_Check_In_Mood__c,
        App_Status__c,
        App_Alert_Unrouted__c,
        App_Consent_Date__c,
        App_Sobriety_Date__c,
        App_Reminder_Preference__c,
        First_App_Login__c,
        Last_App_Login__c,
        Sobriety_Date__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.areEqual(today, after.App_Last_Check_In__c);
    Assert.areEqual('Active', after.App_Status__c);
    Assert.isFalse(after.App_Alert_Unrouted__c);
    Assert.isNotNull(after.App_Consent_Date__c);
    Assert.areEqual(today.addDays(-100), after.App_Sobriety_Date__c);
    Assert.isNull(after.Sobriety_Date__c, 'staff sobriety date untouched');
    Assert.areEqual('Email', after.App_Reminder_Preference__c);
    Assert.isNotNull(after.First_App_Login__c);
    Assert.isNotNull(after.Last_App_Login__c);

    // (f) re-used link fails with the same neutral result as an unknown token
    Assert.isFalse(reused.ok, 'reused link refused');
    Assert.areEqual(AlumniAppController.LINK_ERROR, reused.error);
    Assert.isNull(reused.sessionToken);
    Assert.areEqual(
      JSON.serialize(unknown),
      JSON.serialize(reused),
      'reuse indistinguishable from unknown token'
    );

    // (g) same-day second check-in updates the one record; no second Task
    Assert.isTrue(secondCheckIn.ok);
    Assert.isFalse(secondCheckIn.showSupport, 'calm answers');
    Assert.areEqual(
      1,
      secondCheckIn.stats.completedLast30,
      'same-day update is not counted twice'
    );
    List<Alumni_Check_In__c> checkIns = [
      SELECT Mood__c, Cravings__c, Check_In_Date__c, Note__c
      FROM Alumni_Check_In__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areEqual(1, checkIns.size(), 'one record per Mountain day');
    // A calmer resubmit the same day must not erase what was reported earlier.
    Assert.areEqual('Struggling', checkIns[0].Mood__c, 'more severe mood kept');
    Assert.areEqual(
      'High',
      checkIns[0].Cravings__c,
      'more severe cravings kept'
    );
    Assert.areEqual(
      'ZZ synthetic note <b>not markup</b>',
      checkIns[0].Note__c,
      'earlier note kept (second submit had no note)'
    );
    Assert.areEqual(today, checkIns[0].Check_In_Date__c);
    Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
    Assert.areEqual(
      'Struggling',
      [SELECT Last_Check_In_Mood__c FROM Alumni__c WHERE Id = :a.Id]
      .Last_Check_In_Mood__c,
      'roll-up follows the kept (more severe) mood of the day'
    );

    // (e) audit trail
    List<String> types = auditTypes(a.Id);
    System.debug(LoggingLevel.INFO, 'E2E alumnus 1 audit: ' + types);
    Assert.areEqual(1, countOf(types, 'ALUMNI_APP_INVITE_CREATED'), 'invite');
    Assert.areEqual(1, countOf(types, 'ALUMNI_APP_LINK_REDEEMED'), 'redeem');
    Assert.areEqual(1, countOf(types, 'ALUMNI_APP_SESSION_STARTED'));
    Assert.areEqual(
      2,
      countOf(types, 'ALUMNI_APP_IDENTITY_FAILED'),
      'wrong DOB x2'
    );
    Assert.areEqual(1, countOf(types, 'ALUMNI_APP_LOGIN'), 'success');
    Assert.areEqual(1, countOf(types, 'ALUMNI_APP_FIRST_RUN_COMPLETED'));
    Assert.areEqual(2, countOf(types, 'ALUMNI_APP_CHECK_IN'), 'check-ins');
    Assert.areEqual(
      1,
      countOf(types, 'ALUMNI_APP_REDEEM_FAILED'),
      'reused link audited'
    );
    Assert.isTrue(
      types.indexOf('ALUMNI_APP_LINK_REDEEMED') <
      types.indexOf('ALUMNI_APP_IDENTITY_FAILED'),
      'redeem before DOB attempts'
    );
    // Audit rows never carry the raw link, the session token or any DOB tried.
    assertNoSecretsInAudit(
      new List<String>{ link, redeemed.sessionToken },
      new List<Date>{ DOB_1, DOB_1.addDays(1), DOB_1.addYears(-1) }
    );
    assertNoSmsQueued();

    // (h) status refresh subflow keeps a fresh login Active
    Assert.areEqual('Active', computeStatus(a.Id));
  }

  // ---------- alumnus 2: blank app date -> staff date; owner routing ----------

  @IsTest
  static void alumnus2_staffSobrietyDateAndAlertToRecordOwner() {
    User g = guest();
    Alumni__c a = alumnus(NAME_2);
    Assert.isNull(a.Alumni_Coordinator__c);
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');

    AlumniAppController.HomeData home;
    AlumniAppController.CheckInResult checkIn;
    Test.startTest();
    System.runAs(g) {
      AlumniAppController.SessionResult s = AlumniAppController.redeemLink(
        link
      );
      Assert.isTrue(s.ok);
      Assert.isTrue(
        AlumniAppController.confirmIdentity(s.sessionToken, DOB_2).ok
      );
      Assert.isTrue(
        AlumniAppController.completeFirstRun(s.sessionToken, null, true, null)
          .ok
      );
      home = AlumniAppController.getHome(s.sessionToken);
      checkIn = AlumniAppController.submitCheckIn(
        s.sessionToken,
        'Good',
        'High',
        null,
        false
      );
    }
    assertNoEmailSent();
    Test.stopTest();

    Assert.areEqual(45, home.daysSober, 'falls back to staff Sobriety_Date__c');
    Assert.areEqual(15, home.daysToNextMilestone);
    Assert.areEqual('60-day', home.nextMilestoneLabel);
    Assert.isNull(home.coordinatorName);
    Assert.isTrue(checkIn.ok);
    Assert.isTrue(checkIn.showSupport, 'High cravings alone shows support');
    Task t = [SELECT OwnerId, Priority FROM Task WHERE WhatId = :a.Id];
    Assert.areEqual(a.OwnerId, t.OwnerId, 'routed to record owner');
    Assert.areEqual('High', t.Priority);
    Alumni__c after = [
      SELECT App_Reminder_Preference__c, App_Sobriety_Date__c, App_Status__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.areEqual('None', after.App_Reminder_Preference__c);
    Assert.isNull(after.App_Sobriety_Date__c);
    Assert.areEqual('Active', after.App_Status__c);
    Assert.areEqual('Active', computeStatus(a.Id));
    assertNoSmsQueued();
  }

  // ---------- alumnus 3: lockout, re-invite, configured owner / unrouted ----------

  @IsTest
  static void alumnus3_lockoutAfterFiveWrongThenReinviteAndConfiguredOwner() {
    User g = guest();
    Alumni__c a = alumnus(NAME_3);
    Id onCall = [
      SELECT Id
      FROM User
      WHERE LastName = 'ZZ E2E e2ecoord'
    ]
    .Id;
    AlumniAppController.setAlertOwnerForTest(onCall);
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');

    List<Boolean> wrong = new List<Boolean>();
    Boolean rightWhileLocked;
    AlumniAppController.HomeData lockedHome;
    String lockedSession;
    Test.startTest();
    System.runAs(g) {
      AlumniAppController.SessionResult s = AlumniAppController.redeemLink(
        link
      );
      Assert.isTrue(s.ok);
      lockedSession = s.sessionToken;
      for (Integer i = 1; i <= 5; i++) {
        wrong.add(
          AlumniAppController.confirmIdentity(s.sessionToken, DOB_3.addDays(i))
            .ok
        );
      }
      rightWhileLocked = AlumniAppController.confirmIdentity(
          s.sessionToken,
          DOB_3
        )
        .ok;
      lockedHome = AlumniAppController.getHome(s.sessionToken);
    }

    // Staff send a fresh link; the new invite has its own counter.
    String link2 = AlumniTokenService.createInvite(a.Id, 'Manual');
    Boolean afterReinvite;
    AlumniAppController.CheckInResult checkIn;
    String session2;
    System.runAs(g) {
      AlumniAppController.SessionResult s2 = AlumniAppController.redeemLink(
        link2
      );
      Assert.isTrue(s2.ok);
      session2 = s2.sessionToken;
      afterReinvite = AlumniAppController.confirmIdentity(
          s2.sessionToken,
          DOB_3
        )
        .ok;
      AlumniAppController.completeFirstRun(s2.sessionToken, null, true, 'None');
      checkIn = AlumniAppController.submitCheckIn(
        s2.sessionToken,
        'Need support',
        'None',
        null,
        false
      );
    }
    assertNoEmailSent();
    Test.stopTest();

    for (Boolean w : wrong) {
      Assert.isFalse(w);
    }
    Assert.isFalse(rightWhileLocked, 'correct DOB refused once locked');
    Assert.isFalse(lockedHome.ok, 'locked session gets no data');
    Assert.areEqual(
      AlumniSessionService.MAX_ATTEMPTS,
      [
        SELECT Failed_Attempts__c
        FROM Alumni_Invite__c
        WHERE Alumni__c = :a.Id
        ORDER BY CreatedDate, Name
        LIMIT 1
      ]
      .Failed_Attempts__c
    );
    List<String> types = auditTypes(a.Id);
    System.debug(LoggingLevel.INFO, 'E2E alumnus 3 audit: ' + types);
    Assert.areEqual(5, countOf(types, 'ALUMNI_APP_IDENTITY_FAILED'));
    Assert.areEqual(
      2,
      countOf(types, 'ALUMNI_APP_IDENTITY_LOCKED'),
      'locked at 5th failure and on the attempt after'
    );
    Assert.isTrue(afterReinvite, 'fresh invite unlocks');
    Assert.isTrue(checkIn.ok);
    Assert.isTrue(checkIn.showSupport);
    Task t = [SELECT OwnerId, Priority FROM Task WHERE WhatId = :a.Id];
    Assert.areEqual(
      onCall,
      t.OwnerId,
      'inactive coordinator + owner -> configured alert owner'
    );
    Assert.isFalse(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c
    );
    List<Date> tried = new List<Date>{ DOB_3 };
    for (Integer i = 1; i <= 5; i++) {
      tried.add(DOB_3.addDays(i));
    }
    assertNoSecretsInAudit(
      new List<String>{ link, link2, lockedSession, session2 },
      tried
    );
    assertNoSmsQueued();
  }

  @IsTest
  static void alumnus3_nobodyToRouteTo_flagsUnroutedAndKeepsCheckIn() {
    User g = guest();
    Alumni__c a = alumnus(NAME_3);
    AlumniAppController.setAlertOwnerForTest(null);
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');

    AlumniAppController.CheckInResult checkIn;
    Test.startTest();
    System.runAs(g) {
      AlumniAppController.SessionResult s = AlumniAppController.redeemLink(
        link
      );
      Assert.isTrue(
        AlumniAppController.confirmIdentity(s.sessionToken, DOB_3).ok
      );
      checkIn = AlumniAppController.submitCheckIn(
        s.sessionToken,
        'Struggling',
        'High',
        null,
        false
      );
    }
    assertNoEmailSent();
    Test.stopTest();

    Assert.isTrue(checkIn.ok, 'check-in still saved');
    Assert.isTrue(checkIn.showSupport);
    Assert.areEqual(0, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
    Alumni__c after = [
      SELECT App_Alert_Unrouted__c, App_Last_Check_In__c, App_Status__c
      FROM Alumni__c
      WHERE Id = :a.Id
    ];
    Assert.isTrue(after.App_Alert_Unrouted__c, 'staff flag set');
    Assert.areEqual(denverToday(), after.App_Last_Check_In__c);
    Assert.areEqual('Active', after.App_Status__c);
    Assert.areEqual(1, countOf(auditTypes(a.Id), 'ALUMNI_APP_ALERT_UNROUTED'));
    assertNoSmsQueued();
  }
}
