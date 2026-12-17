/**
 * Recovery, Events, Resources and Support pages: getRecovery, getEvents, getResources,
 * getSupport and requestCallback, called AS THE REAL GUEST USER of the Intrepid Connect site
 * (Site.Name Intrepid_Connect1), exactly as the LWCs call them. Staff steps (creating alumni,
 * invites, events and resources) run as the test's own user. All data is synthetic; invites
 * use the Manual channel, so nothing is ever sent.
 */
@IsTest
private class AlumniAppPagesTest {
  private static final String SITE_NAME = 'Intrepid_Connect1';
  private static final Date DOB = Date.newInstance(1992, 2, 14);
  private static final String SECRET_NOTE = 'ZZ-private-note-7731';
  private static final String INVALID = AlumniAppController.SESSION_INVALID;
  private static final String UNAVAILABLE = AlumniAppController.SESSION_ERROR;

  // ---------- helpers ----------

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
    return g;
  }

  private static Alumni__c makeAlumnus(String firstName, Id coordinatorId) {
    Alumni__c a = new Alumni__c(
      Alumni_First_Name__c = firstName,
      Alumni_Last_Name__c = 'Synthetic',
      Patient_DOB__c = DOB,
      Alumni_Coordinator__c = coordinatorId
    );
    insert a;
    return a;
  }

  /** Staff creates a Manual invite; the guest redeems it and confirms the date of birth. */
  private static String signInAsGuest(Alumni__c a, Boolean confirm) {
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');
    String session;
    System.runAs(guest()) {
      AlumniAppController.SessionResult r = AlumniAppController.redeemLink(
        link
      );
      Assert.isTrue(r.ok, 'redeem ok');
      session = r.sessionToken;
      if (confirm) {
        Assert.isTrue(
          AlumniAppController.confirmIdentity(session, DOB).ok,
          'identity confirmed'
        );
      }
    }
    return session;
  }

  private static User makeUser(String tag, String phone) {
    User u = new User(
      ProfileId = UserInfo.getProfileId(),
      LastName = 'ZZ Pages ' + tag,
      Alias = ('zp' + tag).left(8),
      Email = 'zz.pages.' + tag + '@example.invalid',
      Username = 'zz.pages.' +
        tag +
        '.' +
        System.currentTimeMillis() +
        '@example.invalid',
      Phone = phone,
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

  private static String allAuditText() {
    String text = '';
    for (App_Audit_Event__c e : [
      SELECT Name, Event_Type__c, Summary__c, Metadata_JSON__c
      FROM App_Audit_Event__c
      WITH SYSTEM_MODE
    ]) {
      text += e.Name + e.Event_Type__c + e.Summary__c + e.Metadata_JSON__c;
    }
    return text;
  }

  private static List<Task> callbackTasks(Id alumniId) {
    return [
      SELECT
        Id,
        OwnerId,
        Subject,
        Priority,
        ActivityDate,
        Description,
        App_Callback_Note__c,
        Status,
        IsClosed
      FROM Task
      WHERE
        WhatId = :alumniId
        AND Subject = :AlumniAppController.CALLBACK_SUBJECT
      WITH SYSTEM_MODE
      ORDER BY CreatedDate, Id
    ];
  }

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
          Mood__c = 'Struggling',
          Cravings__c = 'High',
          Note__c = SECRET_NOTE,
          Wants_Follow_Up__c = true
        )
      );
    }
    insert rows;
  }

  private static Alumni_Event__c event(
    String title,
    Datetime startAt,
    Boolean published
  ) {
    return new Alumni_Event__c(
      Title__c = title,
      Start__c = startAt,
      Published__c = published,
      Category__c = 'Social'
    );
  }

  private static Alumni_Resource__c resource(
    String title,
    String category,
    Integer sortOrder,
    Boolean published
  ) {
    return new Alumni_Resource__c(
      Title__c = title,
      Category__c = category,
      Sort_Order__c = sortOrder,
      Published__c = published
    );
  }

  // ---------- getRecovery ----------

  @IsTest
  static void getRecovery_returnsOwnDaysMilestonesAndCheckInDatesOnly() {
    Alumni__c a = makeAlumnus('ZZ Recovery A', null);
    Alumni__c b = makeAlumnus('ZZ Recovery B', null);
    Date today = denverToday();
    update new Alumni__c(Id = a.Id, App_Sobriety_Date__c = today.addDays(-100));
    seedCheckIns(a.Id, new List<Integer>{ 0, 1, 5, 29, 30 });
    seedCheckIns(b.Id, new List<Integer>{ 2, 3, 4 });
    String session = signInAsGuest(a, true);

    AlumniAppController.RecoveryData r;
    System.runAs(guest()) {
      r = AlumniAppController.getRecovery(session);
    }

    Assert.isTrue(r.ok);
    Assert.isNull(r.error);
    Assert.areEqual(100, r.daysSober);
    Assert.areEqual(today.addDays(-100), r.sobrietyDate);
    Assert.areEqual(80, r.daysToNextMilestone);
    Assert.areEqual('6 months', r.nextMilestoneLabel);
    List<String> labels = new List<String>();
    List<Boolean> reached = new List<Boolean>();
    List<Integer> away = new List<Integer>();
    List<Integer> days = new List<Integer>();
    for (AlumniAppController.MilestoneItem m : r.milestones) {
      labels.add(m.label);
      reached.add(m.reached);
      away.add(m.daysAway);
      days.add(m.days);
    }
    Assert.areEqual(
      new List<String>{
        '30 days',
        '60 days',
        '90 days',
        '6 months',
        '9 months',
        '1 year'
      },
      labels
    );
    Assert.areEqual(new List<Integer>{ 30, 60, 90, 180, 270, 365 }, days);
    Assert.areEqual(
      new List<Boolean>{ true, true, true, false, false, false },
      reached
    );
    Assert.areEqual(new List<Integer>{ 0, 0, 0, 80, 170, 265 }, away);

    Assert.areEqual(30, r.checkInDays.size());
    Assert.areEqual(today.addDays(-29), r.checkInDays[0].day, 'oldest first');
    Assert.areEqual(today, r.checkInDays[29].day, 'today last');
    Set<Date> checked = new Set<Date>();
    for (AlumniAppController.CheckInDay d : r.checkInDays) {
      if (d.checkedIn) {
        checked.add(d.day);
      }
    }
    Assert.areEqual(
      new Set<Date>{
        today,
        today.addDays(-1),
        today.addDays(-5),
        today.addDays(-29)
      },
      checked,
      'own check-ins in the window only (day 30 out, other alumnus out)'
    );

    String payload = JSON.serialize(r);
    for (
      String forbidden : new List<String>{
        SECRET_NOTE,
        'Struggling',
        'High',
        'mood',
        'Mood',
        'note',
        'craving',
        'Craving',
        'FollowUp',
        String.valueOf(a.Id),
        String.valueOf(b.Id)
      }
    ) {
      Assert.isFalse(
        payload.contains(forbidden),
        'recovery payload must not contain ' + forbidden + ': ' + payload
      );
    }
  }

  @IsTest
  static void getRecovery_staffDateFallbackAndEmptyStateWithoutDate() {
    Alumni__c staffDated = makeAlumnus('ZZ Recovery Staff', null);
    update new Alumni__c(
      Id = staffDated.Id,
      Sobriety_Date__c = denverToday().addDays(-45)
    );
    Alumni__c undated = makeAlumnus('ZZ Recovery None', null);
    Alumni__c future = makeAlumnus('ZZ Recovery Future', null);
    update new Alumni__c(
      Id = future.Id,
      Sobriety_Date__c = denverToday().addDays(3)
    );
    String s1 = signInAsGuest(staffDated, true);
    String s2 = signInAsGuest(undated, true);
    String s3 = signInAsGuest(future, true);

    AlumniAppController.RecoveryData r1;
    AlumniAppController.RecoveryData r2;
    AlumniAppController.RecoveryData r3;
    System.runAs(guest()) {
      r1 = AlumniAppController.getRecovery(s1);
      r2 = AlumniAppController.getRecovery(s2);
      r3 = AlumniAppController.getRecovery(s3);
    }

    Assert.areEqual(45, r1.daysSober);
    Assert.areEqual(denverToday().addDays(-45), r1.sobrietyDate);
    Assert.areEqual(15, r1.daysToNextMilestone);
    Assert.areEqual('60-day', r1.nextMilestoneLabel);
    for (
      AlumniAppController.RecoveryData r : new List<AlumniAppController.RecoveryData>{
        r2,
        r3
      }
    ) {
      Assert.isTrue(r.ok);
      Assert.isNull(r.daysSober);
      Assert.isNull(r.sobrietyDate);
      Assert.isTrue(r.milestones.isEmpty());
      Assert.areEqual(30, r.checkInDays.size());
      for (AlumniAppController.CheckInDay d : r.checkInDays) {
        Assert.isFalse(d.checkedIn);
      }
    }
  }

  /** The first milestone not reached in the list is always the ring's next milestone. */
  private static void assertListMatchesRing(Integer daysSober) {
    List<AlumniAppController.MilestoneItem> items = AlumniAppController.recoveryMilestones(
      daysSober
    );
    AlumniAppController.Milestone ring = AlumniAppController.nextMilestone(
      daysSober
    );
    AlumniAppController.MilestoneItem firstOpen;
    for (AlumniAppController.MilestoneItem m : items) {
      Assert.areEqual(daysSober >= m.days, m.reached, 'reached at ' + m.days);
      Assert.areEqual(Math.max(0, m.days - daysSober), m.daysAway);
      if (!m.reached && firstOpen == null) {
        firstOpen = m;
      }
    }
    Assert.isNotNull(
      firstOpen,
      'the next milestone is always listed: ' + daysSober
    );
    Assert.areEqual(ring.daysTo, firstOpen.daysAway, 'day ' + daysSober);
    Assert.areEqual(
      ring.label.replace('-day', ' days'),
      firstOpen.label,
      'day ' + daysSober
    );
    Assert.isFalse(
      items[items.size() - 1].reached,
      'the list ends at the next milestone'
    );
  }

  @IsTest
  static void recoveryMilestones_listAndRingAgreeBeforeAndAfterOneYear() {
    for (
      Integer d : new List<Integer>{
        0,
        29,
        30,
        200,
        269,
        270,
        364,
        365,
        400,
        800
      }
    ) {
      assertListMatchesRing(d);
    }
    List<AlumniAppController.MilestoneItem> at200 = AlumniAppController.recoveryMilestones(
      200
    );
    Assert.areEqual('9 months', at200[4].label);
    Assert.areEqual(70, at200[4].daysAway);
    Assert.areEqual(6, at200.size());

    List<AlumniAppController.MilestoneItem> at400 = AlumniAppController.recoveryMilestones(
      400
    );
    Assert.areEqual(7, at400.size());
    Assert.areEqual('1 year', at400[5].label);
    Assert.isTrue(at400[5].reached);
    Assert.areEqual('2 years', at400[6].label);
    Assert.areEqual(730, at400[6].days);
    Assert.areEqual(330, at400[6].daysAway);

    List<AlumniAppController.MilestoneItem> at800 = AlumniAppController.recoveryMilestones(
      800
    );
    Assert.areEqual('3 years', at800[at800.size() - 1].label);
    Assert.isTrue(at800[at800.size() - 2].reached, '2 years reached');
  }

  @IsTest
  static void getRecovery_atDay200ShowsNineMonthsInRingAndList() {
    Alumni__c a = makeAlumnus('ZZ Recovery 200', null);
    update new Alumni__c(
      Id = a.Id,
      App_Sobriety_Date__c = denverToday().addDays(-200)
    );
    String session = signInAsGuest(a, true);
    AlumniAppController.RecoveryData r;
    System.runAs(guest()) {
      r = AlumniAppController.getRecovery(session);
    }
    Assert.areEqual(200, r.daysSober);
    Assert.areEqual('9 months', r.nextMilestoneLabel);
    Assert.areEqual(70, r.daysToNextMilestone);
    AlumniAppController.MilestoneItem firstOpen;
    for (AlumniAppController.MilestoneItem m : r.milestones) {
      if (!m.reached && firstOpen == null) {
        firstOpen = m;
      }
    }
    Assert.areEqual('9 months', firstOpen.label);
    Assert.areEqual(70, firstOpen.daysAway);
  }

  // ---------- session checks for every new method ----------

  private static Map<String, String> errorsFor(String token) {
    Map<String, String> out = new Map<String, String>();
    AlumniAppController.RecoveryData r = AlumniAppController.getRecovery(token);
    Assert.isFalse(r.ok);
    Assert.isNull(r.checkInDays);
    out.put('getRecovery', JSON.serialize(r));
    AlumniAppController.EventsData e = AlumniAppController.getEvents(token);
    Assert.isFalse(e.ok);
    Assert.isNull(e.events);
    out.put('getEvents', JSON.serialize(e));
    AlumniAppController.ResourcesData res = AlumniAppController.getResources(
      token
    );
    Assert.isFalse(res.ok);
    Assert.isNull(res.resources);
    out.put('getResources', JSON.serialize(res));
    AlumniAppController.SupportData s = AlumniAppController.getSupport(token);
    Assert.isFalse(s.ok);
    Assert.isNull(s.coordinatorName);
    out.put('getSupport', JSON.serialize(s));
    AlumniAppController.CallbackResult c = AlumniAppController.requestCallback(
      token,
      'Coordinator',
      'Morning',
      SECRET_NOTE
    );
    Assert.isFalse(c.ok);
    Assert.isFalse(c.alreadyRequested);
    out.put('requestCallback', JSON.serialize(c));
    return out;
  }

  @IsTest
  static void newMethods_refuseBadUnverifiedAndRevokedSessionsIdentically() {
    User coordinator = makeUser('sesscoord', '555-010-0177');
    Alumni__c revoked = makeAlumnus('ZZ Revoked', coordinator.Id);
    Alumni__c unverified = makeAlumnus('ZZ Unverified', coordinator.Id);
    String revokedSession = signInAsGuest(revoked, true);
    String unverifiedSession = signInAsGuest(unverified, false);
    update new Alumni__c(Id = revoked.Id, App_Status__c = 'Revoked');

    List<Map<String, String>> results = new List<Map<String, String>>();
    System.runAs(guest()) {
      for (
        String token : new List<String>{
          'unknown-token',
          '',
          null,
          revokedSession,
          unverifiedSession
        }
      ) {
        results.add(errorsFor(token));
      }
    }

    Map<String, String> baseline = results[0];
    for (Map<String, String> r : results) {
      for (String method : r.keySet()) {
        Assert.areEqual(
          baseline.get(method),
          r.get(method),
          method + ' must look identical for every refused session'
        );
        Assert.isTrue(
          r.get(method).contains('"error":"' + INVALID + '"'),
          method + ' returns SESSION_INVALID: ' + r.get(method)
        );
      }
    }
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Task WHERE WhatId IN (:revoked.Id, :unverified.Id)],
      'no call-back Task for a refused session'
    );
    Assert.isFalse(allAuditText().contains(SECRET_NOTE), 'note never audited');
  }

  // ---------- getEvents ----------

  @IsTest
  static void getEvents_onlyPublishedFromTodayInStartOrderWithSafeLinks() {
    Alumni__c a = makeAlumnus('ZZ Events', null);
    Date today = denverToday();
    Datetime dayStart = AlumniAppController.denverStartOfDay(today);
    Alumni_Event__c later = event('ZZ Later', System.now().addDays(10), true);
    later.Link__c = 'http://insecure.example/event';
    Alumni_Event__c soon = event('ZZ Soon', System.now().addDays(2), true);
    soon.Link__c = '  https://ok.example/event  ';
    soon.Location__c = 'Online';
    soon.Category__c = 'Workshop';
    soon.End__c = System.now().addDays(2).addHours(1);
    soon.Description__c = 'D'.repeat(2000);
    Alumni_Event__c earlyToday = event('ZZ Early today', dayStart, true);
    earlyToday.Link__c = 'javascript:alert(1)';
    Alumni_Event__c yesterday = event(
      'ZZ Yesterday',
      dayStart.addMinutes(-1),
      true
    );
    Alumni_Event__c draft = event('ZZ Draft', System.now().addDays(1), false);
    insert new List<Alumni_Event__c>{
      later,
      soon,
      earlyToday,
      yesterday,
      draft
    };
    String session = signInAsGuest(a, true);

    AlumniAppController.EventsData d;
    System.runAs(guest()) {
      d = AlumniAppController.getEvents(session);
    }

    Assert.isTrue(d.ok);
    List<String> titles = new List<String>();
    for (AlumniAppController.EventItem e : d.events) {
      titles.add(e.title);
    }
    Assert.areEqual(
      new List<String>{ 'ZZ Early today', 'ZZ Soon', 'ZZ Later' },
      titles,
      'published, from the start of today (Denver), soonest first'
    );
    Assert.isNull(d.events[0].link, 'javascript: link dropped');
    Assert.areEqual('https://ok.example/event', d.events[1].link);
    Assert.isNull(d.events[2].link, 'http link dropped');
    Assert.areEqual('Online', d.events[1].location);
    Assert.areEqual('Workshop', d.events[1].category);
    Assert.areEqual(soon.Start__c, d.events[1].startAt);
    Assert.areEqual(soon.End__c, d.events[1].endAt);
    Assert.areEqual(2000, d.events[1].description.length());
    Assert.isNull(d.events[0].description);
    String payload = JSON.serialize(d);
    for (
      Alumni_Event__c e : new List<Alumni_Event__c>{ later, soon, earlyToday }
    ) {
      Assert.isFalse(payload.contains(String.valueOf(e.Id)), 'no record Ids');
    }
  }

  @IsTest
  static void getEvents_keepsEventsUntilTheyEnd() {
    Alumni__c a = makeAlumnus('ZZ Events End', null);
    Datetime now = System.now();
    Datetime dayStart = AlumniAppController.denverStartOfDay(denverToday());
    Alumni_Event__c ended = event('ZZ Ended', now.addHours(-3), true);
    ended.End__c = now.addMinutes(-1);
    Alumni_Event__c inProgress = event(
      'ZZ In progress',
      now.addHours(-2),
      true
    );
    inProgress.End__c = now.addHours(1);
    Alumni_Event__c multiDay = event(
      'ZZ Multi-day',
      dayStart.addDays(-2),
      true
    );
    multiDay.End__c = now.addDays(1);
    Alumni_Event__c noEndToday = event('ZZ No end today', dayStart, true);
    Alumni_Event__c noEndYesterday = event(
      'ZZ No end yesterday',
      dayStart.addMinutes(-1),
      true
    );
    Alumni_Event__c endedYesterday = event(
      'ZZ Ended yesterday',
      dayStart.addHours(-5),
      true
    );
    endedYesterday.End__c = dayStart.addHours(-4);
    insert new List<Alumni_Event__c>{
      ended,
      inProgress,
      multiDay,
      noEndToday,
      noEndYesterday,
      endedYesterday
    };
    String session = signInAsGuest(a, true);

    AlumniAppController.EventsData d;
    System.runAs(guest()) {
      d = AlumniAppController.getEvents(session);
    }

    Set<String> titles = new Set<String>();
    for (AlumniAppController.EventItem e : d.events) {
      titles.add(e.title);
    }
    Assert.areEqual(
      new Set<String>{ 'ZZ In progress', 'ZZ Multi-day', 'ZZ No end today' },
      titles,
      'ended events drop out; in-progress and no-end-time events from today stay'
    );
    Assert.areEqual('ZZ Multi-day', d.events[0].title, 'soonest start first');
  }

  @IsTest
  static void getEvents_returnsAtMostFiftyAndEmptyListWhenNone() {
    Alumni__c a = makeAlumnus('ZZ Events Many', null);
    String session = signInAsGuest(a, true);
    AlumniAppController.EventsData empty;
    System.runAs(guest()) {
      empty = AlumniAppController.getEvents(session);
    }
    Assert.isTrue(empty.ok);
    Assert.isTrue(empty.events.isEmpty());

    List<Alumni_Event__c> rows = new List<Alumni_Event__c>();
    for (Integer i = 0; i < 55; i++) {
      rows.add(event('ZZ Event ' + i, System.now().addDays(1 + i), true));
    }
    insert rows;
    AlumniAppController.EventsData d;
    System.runAs(guest()) {
      d = AlumniAppController.getEvents(session);
    }
    Assert.areEqual(50, d.events.size());
    Assert.areEqual('ZZ Event 0', d.events[0].title);
  }

  @IsTest
  static void denverStartOfDay_isLocalMidnightInWinterAndSummer() {
    for (
      Date d : new List<Date>{
        Date.newInstance(2026, 12, 17),
        Date.newInstance(2026, 7, 4),
        Date.newInstance(2026, 3, 8),
        Date.newInstance(2026, 11, 1)
      }
    ) {
      Datetime start = AlumniAppController.denverStartOfDay(d);
      Assert.areEqual(d, AlumniAppController.denverDate(start));
      Assert.areEqual(
        d.addDays(-1),
        AlumniAppController.denverDate(start.addSeconds(-1))
      );
    }
    Assert.areEqual(
      Datetime.newInstanceGmt(2026, 12, 17, 7, 0, 0),
      AlumniAppController.denverStartOfDay(Date.newInstance(2026, 12, 17))
    );
  }

  @IsTest
  static void httpsOnly_keepsOnlyPlainHttpsLinks() {
    Assert.areEqual(
      'https://a.example/x?y=1',
      AlumniAppController.httpsOnly(' https://a.example/x?y=1 ')
    );
    Assert.areEqual(
      'HTTPS://A.EXAMPLE',
      AlumniAppController.httpsOnly('HTTPS://A.EXAMPLE')
    );
    for (
      String bad : new List<String>{
        null,
        '',
        'https://',
        'http://a.example',
        'javascript:alert(1)',
        'tel:988',
        'https://a.example/"onmouseover=x',
        'https://a.example/<script>',
        'https://a.example/ x'
      }
    ) {
      Assert.isNull(AlumniAppController.httpsOnly(bad), 'refused: ' + bad);
    }
  }

  // ---------- getResources ----------

  @IsTest
  static void getResources_groupsByFixedCategoryOrderThenSortOrderThenTitle() {
    Alumni__c a = makeAlumnus('ZZ Resources', null);
    Alumni_Resource__c daily = resource('ZZ Daily', 'Daily life', 1, true);
    Alumni_Resource__c urgentB = resource(
      'ZZ Urgent B',
      'Urgent help',
      null,
      true
    );
    Alumni_Resource__c urgentA = resource(
      'ZZ Urgent A',
      'Urgent help',
      2,
      true
    );
    urgentA.Phone__c = '1-800-662-4357';
    urgentA.Url__c = 'https://example.org/help';
    Alumni_Resource__c community = resource(
      'ZZ Community',
      'Community and meetings',
      5,
      true
    );
    community.Url__c = 'http://example.org/insecure';
    community.Description__c = 'A short plain description.';
    Alumni_Resource__c other = resource('ZZ Other', 'Other', 1, true);
    Alumni_Resource__c blank = resource('ZZ Blank category', null, null, true);
    Alumni_Resource__c draft = resource('ZZ Draft', 'Urgent help', 1, false);
    insert new List<Alumni_Resource__c>{
      daily,
      urgentB,
      urgentA,
      community,
      other,
      blank,
      draft
    };
    String session = signInAsGuest(a, true);

    AlumniAppController.ResourcesData d;
    System.runAs(guest()) {
      d = AlumniAppController.getResources(session);
    }

    Assert.isTrue(d.ok);
    List<String> order = new List<String>();
    for (AlumniAppController.ResourceItem r : d.resources) {
      order.add(r.category + '|' + r.title);
    }
    Assert.areEqual(
      new List<String>{
        'Urgent help|ZZ Urgent A',
        'Urgent help|ZZ Urgent B',
        'Community and meetings|ZZ Community',
        'Daily life|ZZ Daily',
        'Other|ZZ Other',
        'Other|ZZ Blank category'
      },
      order
    );
    Assert.areEqual('1-800-662-4357', d.resources[0].phone);
    Assert.areEqual('https://example.org/help', d.resources[0].url);
    Assert.isNull(d.resources[2].url, 'http link dropped');
    Assert.areEqual('A short plain description.', d.resources[2].description);
    Assert.isFalse(
      JSON.serialize(d).contains(String.valueOf(urgentA.Id)),
      'no record Ids'
    );
  }

  @IsTest
  static void getResources_limitNeverCutsUrgentHelp() {
    Alumni__c a = makeAlumnus('ZZ Resources Many', null);
    List<Alumni_Resource__c> rows = new List<Alumni_Resource__c>();
    for (Integer i = 0; i < AlumniAppController.RESOURCES_LIMIT + 5; i++) {
      rows.add(resource('ZZ Daily ' + i, 'Daily life', 1, true));
    }
    rows.add(resource('ZZ Urgent last by sort', 'Urgent help', null, true));
    rows.add(resource('ZZ Blank last', null, 1, true));
    insert rows;
    String session = signInAsGuest(a, true);

    AlumniAppController.ResourcesData d;
    System.runAs(guest()) {
      d = AlumniAppController.getResources(session);
    }

    Assert.areEqual(AlumniAppController.RESOURCES_LIMIT, d.resources.size());
    Assert.areEqual('ZZ Urgent last by sort', d.resources[0].title);
    Assert.areEqual('Urgent help', d.resources[0].category);
    for (Integer i = 1; i < d.resources.size(); i++) {
      Assert.areEqual('Daily life', d.resources[i].category);
    }
  }

  // ---------- getSupport ----------

  @IsTest
  static void getSupport_showsOwnCoordinatorAndPhoneOnlyWhenActive() {
    User active = makeUser('supact', '(303) 555-0142');
    User inactive = makeUser('supgone', '(303) 555-0143');
    Alumni__c withActive = makeAlumnus('ZZ Support A', active.Id);
    Alumni__c withInactive = makeAlumnus('ZZ Support B', inactive.Id);
    Alumni__c none = makeAlumnus('ZZ Support C', null);
    deactivate(inactive.Id);
    String s1 = signInAsGuest(withActive, true);
    String s2 = signInAsGuest(withInactive, true);
    String s3 = signInAsGuest(none, true);

    AlumniAppController.SupportData d1;
    AlumniAppController.SupportData d2;
    AlumniAppController.SupportData d3;
    System.runAs(guest()) {
      d1 = AlumniAppController.getSupport(s1);
      d2 = AlumniAppController.getSupport(s2);
      d3 = AlumniAppController.getSupport(s3);
    }

    String activeName = [SELECT Name FROM User WHERE Id = :active.Id].Name;
    Assert.isTrue(d1.ok);
    Assert.areEqual(activeName, d1.coordinatorName);
    Assert.areEqual('(303) 555-0142', d1.coordinatorPhone);
    Assert.areEqual('Mon–Fri, 8:00 AM–5:00 PM MT', d1.businessHours);
    Assert.isNotNull(d2.coordinatorName);
    Assert.isNull(d2.coordinatorPhone, 'no phone for an inactive coordinator');
    Assert.isTrue(d3.ok);
    Assert.isNull(d3.coordinatorName);
    Assert.isNull(d3.coordinatorPhone);
    Assert.areEqual(AlumniAppController.BUSINESS_HOURS, d3.businessHours);
  }

  @IsTest
  static void getSupport_returnsAdmissionsAndAlumniTeamLinesWhenSet() {
    Alumni__c a = makeAlumnus('ZZ Support Lines', null);
    String session = signInAsGuest(a, true);
    AlumniAppController.setSupportSettingForTest(
      new Alumni_App_Setting__mdt(
        DeveloperName = AlumniAppController.SETTING_RECORD,
        Admissions_Phone__c = '(303) 555-0142',
        Alumni_Team_Phone__c = '303-555-0143 x12'
      )
    );
    AlumniAppController.SupportData d;
    System.runAs(guest()) {
      d = AlumniAppController.getSupport(session);
    }
    Assert.isTrue(d.ok);
    Assert.areEqual('(303) 555-0142', d.admissionsPhone);
    Assert.areEqual('303-555-0143 x12', d.alumniTeamPhone);
  }

  @IsTest
  static void getSupport_returnsNullLinesWhenBlank() {
    Alumni__c a = makeAlumnus('ZZ Support No Lines', null);
    String session = signInAsGuest(a, true);
    AlumniAppController.setSupportSettingForTest(
      new Alumni_App_Setting__mdt(
        DeveloperName = AlumniAppController.SETTING_RECORD,
        Admissions_Phone__c = '  ',
        Alumni_Team_Phone__c = null
      )
    );
    AlumniAppController.SupportData d;
    System.runAs(guest()) {
      d = AlumniAppController.getSupport(session);
    }
    Assert.isTrue(d.ok);
    Assert.isNull(d.admissionsPhone);
    Assert.isNull(d.alumniTeamPhone);
  }

  @IsTest
  static void getSupport_withNoSettingRecordReturnsNoLines() {
    Alumni__c a = makeAlumnus('ZZ Support No Setting', null);
    String session = signInAsGuest(a, true);
    AlumniAppController.setSupportSettingForTest(null);
    AlumniAppController.SupportData d;
    System.runAs(guest()) {
      d = AlumniAppController.getSupport(session);
    }
    Assert.isTrue(d.ok);
    Assert.isNull(d.admissionsPhone);
    Assert.isNull(d.alumniTeamPhone);
    Assert.areEqual('Mon–Fri, 8:00 AM–5:00 PM MT', d.businessHours);
  }

  @IsTest
  static void getSupport_withTheOrgSettingNeverReturnsABlankLine() {
    // No override: the real Default record of the org. Whatever it holds, a line is either
    // null or has text, so the page never gets an empty number to show.
    Alumni__c a = makeAlumnus('ZZ Support Org Setting', null);
    String session = signInAsGuest(a, true);
    AlumniAppController.SupportData d;
    System.runAs(guest()) {
      d = AlumniAppController.getSupport(session);
    }
    Assert.isTrue(d.ok);
    Assert.isTrue(
      d.admissionsPhone == null || String.isNotBlank(d.admissionsPhone)
    );
    Assert.isTrue(
      d.alumniTeamPhone == null || String.isNotBlank(d.alumniTeamPhone)
    );
  }

  // ---------- requestCallback ----------

  @IsTest
  static void requestCallback_createsOneNeutralTaskForTheCoordinator() {
    User coordinator = makeUser('cbcoord', null);
    Alumni__c a = makeAlumnus('ZZ Callback', coordinator.Id);
    String session = signInAsGuest(a, true);
    String longNote = SECRET_NOTE + ' ' + 'x'.repeat(600);

    AlumniAppController.CallbackResult r;
    System.runAs(guest()) {
      r = AlumniAppController.requestCallback(
        session,
        'alumni TEAM',
        'afternoon',
        longNote
      );
    }

    Assert.isTrue(r.ok);
    Assert.isNull(r.error);
    Assert.isFalse(r.alreadyRequested);
    List<Task> tasks = callbackTasks(a.Id);
    Assert.areEqual(1, tasks.size(), 'exactly one Task');
    Assert.areEqual(1, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
    Task t = tasks[0];
    Assert.areEqual(coordinator.Id, t.OwnerId);
    Assert.areEqual('Alumni app call back requested', t.Subject);
    Assert.areEqual('Normal', t.Priority);
    Assert.areEqual(denverToday(), t.ActivityDate);
    Assert.areEqual(
      'Call back requested: Alumni team, best time afternoon',
      t.Description,
      'neutral facts only in the Description (it can go out in the assignment email)'
    );
    Assert.areEqual(
      longNote.left(AlumniAppController.CALLBACK_NOTE_MAX),
      t.App_Callback_Note__c,
      'note kept in its own field, cut at 255 characters'
    );
    Assert.areEqual(255, AlumniAppController.CALLBACK_NOTE_MAX);
    Assert.isFalse(
      t.Description.contains(SECRET_NOTE),
      'note not in Description'
    );
    Assert.isFalse(t.Subject.contains(SECRET_NOTE));
    Assert.areEqual(1, auditCount('ALUMNI_APP_CALLBACK_REQUESTED'));
    String audits = allAuditText();
    Assert.isTrue(audits.contains('who=Alumni team; bestTime=Afternoon'));
    Assert.isFalse(audits.contains(SECRET_NOTE), 'note never audited');
  }

  @IsTest
  static void requestCallback_capsOpenRequestsAtThreePerDay() {
    User coordinator = makeUser('cbcap', null);
    Alumni__c a = makeAlumnus('ZZ Callback Cap', coordinator.Id);
    String session = signInAsGuest(a, true);

    List<AlumniAppController.CallbackResult> results = new List<AlumniAppController.CallbackResult>();
    System.runAs(guest()) {
      for (Integer i = 0; i < 4; i++) {
        results.add(
          AlumniAppController.requestCallback(
            session,
            'Coordinator',
            'Morning',
            null
          )
        );
      }
    }
    for (Integer i = 0; i < 3; i++) {
      Assert.isTrue(results[i].ok);
      Assert.isFalse(results[i].alreadyRequested);
    }
    Assert.isTrue(results[3].ok, 'the limit is not an error');
    Assert.isNull(results[3].error);
    Assert.isTrue(results[3].alreadyRequested);
    Assert.areEqual(3, callbackTasks(a.Id).size());
    Assert.areEqual(1, auditCount('ALUMNI_APP_CALLBACK_LIMITED'));
    Assert.areEqual(3, auditCount('ALUMNI_APP_CALLBACK_REQUESTED'));

    // Completing one frees a slot for the same day.
    Task first = callbackTasks(a.Id)[0];
    update new Task(Id = first.Id, Status = 'Completed');
    AlumniAppController.CallbackResult after;
    System.runAs(guest()) {
      after = AlumniAppController.requestCallback(
        session,
        'Admissions',
        'Afternoon',
        ''
      );
    }
    Assert.isTrue(after.ok);
    Assert.isFalse(after.alreadyRequested);
    Assert.areEqual(4, callbackTasks(a.Id).size());
  }

  @IsTest
  static void requestCallback_routesToOwnerThenConfiguredOwnerThenFlags() {
    // No coordinator: the record owner (the running user, active).
    Alumni__c ownerRouted = makeAlumnus('ZZ Callback Owner', null);
    // Coordinator and owner inactive: configured owner, then (without one) unrouted.
    User gone = makeUser('cbgone', null);
    Alumni__c configured = new Alumni__c(
      Alumni_First_Name__c = 'ZZ Callback Configured',
      Patient_DOB__c = DOB,
      Alumni_Coordinator__c = gone.Id,
      OwnerId = gone.Id
    );
    Alumni__c unrouted = new Alumni__c(
      Alumni_First_Name__c = 'ZZ Callback Unrouted',
      Patient_DOB__c = DOB,
      Alumni_Coordinator__c = gone.Id,
      OwnerId = gone.Id
    );
    insert new List<Alumni__c>{ configured, unrouted };
    deactivate(gone.Id);
    String s1 = signInAsGuest(ownerRouted, true);
    String s2 = signInAsGuest(configured, true);
    String s3 = signInAsGuest(unrouted, true);
    User onCall = makeUser('cboncall', null);

    AlumniAppController.CallbackResult r1;
    AlumniAppController.CallbackResult r2;
    AlumniAppController.CallbackResult r3;
    System.runAs(guest()) {
      r1 = AlumniAppController.requestCallback(
        s1,
        'Admissions',
        'Morning',
        null
      );
      AlumniAppController.setAlertOwnerForTest(onCall.Id);
      r2 = AlumniAppController.requestCallback(
        s2,
        'Coordinator',
        'Morning',
        null
      );
      AlumniAppController.setAlertOwnerForTest(null);
      r3 = AlumniAppController.requestCallback(
        s3,
        'Coordinator',
        'Afternoon',
        SECRET_NOTE
      );
    }

    Assert.isTrue(r1.ok && r2.ok, 'routed: a Task exists, so ok');
    Assert.isNull(r1.error);
    Assert.isFalse(r3.ok, 'nobody to route to: never reported as sent');
    Assert.areEqual(AlumniAppController.CALLBACK_NOT_SENT, r3.error);
    Assert.isFalse(r3.alreadyRequested);
    Assert.areEqual(
      UserInfo.getUserId(),
      callbackTasks(ownerRouted.Id)[0].OwnerId
    );
    Assert.areEqual(onCall.Id, callbackTasks(configured.Id)[0].OwnerId);
    Assert.areEqual(0, callbackTasks(unrouted.Id).size());
    Assert.isTrue(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :unrouted.Id]
      .App_Alert_Unrouted__c,
      'nobody to route to: flagged for staff'
    );
    Assert.isFalse(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :configured.Id]
      .App_Alert_Unrouted__c
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_ALERT_UNROUTED'));
    Assert.isTrue(allAuditText().contains('alert=unrouted'));
    Assert.isFalse(allAuditText().contains(SECRET_NOTE));
  }

  @IsTest
  static void requestCallback_failedInsertIsNotReportedAsSent() {
    User coordinator = makeUser('cbfail', null);
    Alumni__c a = makeAlumnus('ZZ Callback Fail', coordinator.Id);
    String session = signInAsGuest(a, true);

    AlumniAppController.CallbackResult failed;
    AlumniAppController.CallbackResult later;
    System.runAs(guest()) {
      AlumniAppController.setAlertOwnerForTest(null);
      AlumniAppController.forcedTaskFailures = 5;
      failed = AlumniAppController.requestCallback(
        session,
        'Coordinator',
        'Morning',
        SECRET_NOTE
      );
      AlumniAppController.forcedTaskFailures = 0;
      later = AlumniAppController.requestCallback(
        session,
        'Coordinator',
        'Morning',
        SECRET_NOTE
      );
    }

    Assert.isFalse(failed.ok, 'no Task: never reported as sent');
    Assert.areEqual(AlumniAppController.CALLBACK_NOT_SENT, failed.error);
    Assert.isFalse(failed.alreadyRequested);
    Assert.isTrue(
      [SELECT App_Alert_Unrouted__c FROM Alumni__c WHERE Id = :a.Id]
      .App_Alert_Unrouted__c,
      'flag kept for staff (not rolled back)'
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_ALERT_FAILED'));
    Assert.isTrue(allAuditText().contains('alert=failed'));
    Assert.isTrue(later.ok, 'a later attempt that creates a Task is ok');
    Assert.isNull(later.error);
    List<Task> tasks = callbackTasks(a.Id);
    Assert.areEqual(1, tasks.size(), 'only the successful attempt made a Task');
    Assert.areEqual(coordinator.Id, tasks[0].OwnerId);
    Assert.areEqual(SECRET_NOTE, tasks[0].App_Callback_Note__c);
    Assert.isFalse(allAuditText().contains(SECRET_NOTE), 'note never audited');
  }

  @IsTest
  static void requestCallback_refusesUnknownChoicesWithoutATask() {
    Alumni__c a = makeAlumnus('ZZ Callback Bad', null);
    String session = signInAsGuest(a, true);
    List<AlumniAppController.CallbackResult> results = new List<AlumniAppController.CallbackResult>();
    System.runAs(guest()) {
      results.add(
        AlumniAppController.requestCallback(session, 'Doctor', 'Morning', null)
      );
      results.add(
        AlumniAppController.requestCallback(
          session,
          'Coordinator',
          'Midnight',
          null
        )
      );
      results.add(
        AlumniAppController.requestCallback(session, null, null, SECRET_NOTE)
      );
      results.add(
        AlumniAppController.requestCallback(
          session,
          'Coordinator',
          'Evening',
          null
        )
      );
    }
    for (AlumniAppController.CallbackResult r : results) {
      Assert.isFalse(r.ok);
      Assert.areEqual(UNAVAILABLE, r.error);
      Assert.isFalse(r.alreadyRequested);
    }
    Assert.areEqual(0, [SELECT COUNT() FROM Task WHERE WhatId = :a.Id]);
    Assert.areEqual(4, auditCount('ALUMNI_APP_CALLBACK_REJECTED'));
    Assert.isFalse(allAuditText().contains(SECRET_NOTE));
  }

  // ---------- unexpected errors ----------

  @IsTest
  static void newMethods_unexpectedErrorsReturnNeutralUnavailableAndRollBack() {
    User coordinator = makeUser('faultco', '555-010-0188');
    Alumni__c a = makeAlumnus('ZZ Fault', coordinator.Id);
    insert event('ZZ Fault event', System.now().addDays(1), true);
    insert resource('ZZ Fault resource', 'Other', 1, true);
    String session = signInAsGuest(a, true);

    Map<String, String> got = new Map<String, String>();
    System.runAs(guest()) {
      AlumniAppController.forceUnexpectedError = true;
      got.put(
        'getRecovery',
        JSON.serialize(AlumniAppController.getRecovery(session))
      );
      got.put(
        'getEvents',
        JSON.serialize(AlumniAppController.getEvents(session))
      );
      got.put(
        'getResources',
        JSON.serialize(AlumniAppController.getResources(session))
      );
      got.put(
        'getSupport',
        JSON.serialize(AlumniAppController.getSupport(session))
      );
      got.put(
        'requestCallback',
        JSON.serialize(
          AlumniAppController.requestCallback(
            session,
            'Coordinator',
            'Morning',
            SECRET_NOTE
          )
        )
      );
      AlumniAppController.forceUnexpectedError = false;
    }

    Assert.areEqual(
      JSON.serialize(new AlumniAppController.RecoveryData()),
      got.get('getRecovery')
    );
    Assert.areEqual(
      JSON.serialize(new AlumniAppController.EventsData()),
      got.get('getEvents')
    );
    Assert.areEqual(
      JSON.serialize(new AlumniAppController.ResourcesData()),
      got.get('getResources')
    );
    Assert.areEqual(
      JSON.serialize(new AlumniAppController.SupportData()),
      got.get('getSupport')
    );
    Assert.areEqual(
      JSON.serialize(new AlumniAppController.CallbackResult()),
      got.get('requestCallback')
    );
    for (String json : got.values()) {
      Assert.isTrue(json.contains('"error":"' + UNAVAILABLE + '"'), json);
      Assert.isTrue(json.contains('"ok":false'), json);
    }
    Assert.areEqual(5, auditCount('ALUMNI_APP_CONTROLLER_ERROR'));
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Task WHERE WhatId = :a.Id],
      'Task rolled back'
    );
    Assert.areEqual(
      0,
      auditCount('ALUMNI_APP_CALLBACK_REQUESTED'),
      'audit rolled back'
    );
    Assert.isFalse(allAuditText().contains(SECRET_NOTE));
  }
}
