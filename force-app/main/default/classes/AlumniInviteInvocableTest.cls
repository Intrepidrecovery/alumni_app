@IsTest
private class AlumniInviteInvocableTest {
  private class RecordingSender implements AlumniMessageSender {
    public List<String> urls = new List<String>();
    public void send(Alumni__c alumnus, String channel, String url) {
      urls.add(url);
    }
  }

  private static Alumni__c makeAlumnus(
    String phone,
    String email,
    Boolean optOut,
    String pref
  ) {
    Alumni__c a = new Alumni__c(
      Phone_Number__c = phone,
      Alumni_Email__c = email,
      SMS_Opt_Out__c = optOut,
      Preferred_Contact_Method__c = pref,
      Patient_DOB__c = Date.newInstance(1990, 4, 12)
    );
    insert a;
    return a;
  }

  private static AlumniInviteInvocable.Request req(Id id, String channel) {
    AlumniInviteInvocable.Request r = new AlumniInviteInvocable.Request();
    r.alumniId = id;
    r.channel = channel;
    return r;
  }

  private static RecordingSender useSenders() {
    RecordingSender s = new RecordingSender();
    AlumniInviteInvocable.emailSenderOverride = s;
    AlumniInviteInvocable.smsSenderOverride = s;
    AlumniInviteInvocable.setBaseUrlForTest('https://example.test/connect');
    return s;
  }

  @IsTest
  static void sendInvite_createsPendingInviteAndSetsStatusInvited() {
    RecordingSender s = useSenders();
    Alumni__c a = makeAlumnus(
      '(303) 555-0201',
      'a1@example.com',
      false,
      'Text'
    );

    Test.startTest();
    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, null) }
    );
    Test.stopTest();

    Assert.isTrue(out[0].success, out[0].message);
    Assert.areEqual('SMS', out[0].channelUsed, 'Text preference maps to SMS');
    Assert.areEqual(1, s.urls.size());
    Alumni_Invite__c inv = [
      SELECT Status__c, Channel__c
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areEqual('Pending', inv.Status__c);
    Assert.areEqual(
      'Invited',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
  }

  @IsTest
  static void sendInvite_emailPreferenceUsesEmailChannel() {
    useSenders();
    Alumni__c a = makeAlumnus(
      '(303) 555-0202',
      'a2@example.com',
      false,
      'Email'
    );
    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, null) }
    );
    Assert.areEqual('Email', out[0].channelUsed);
  }

  @IsTest
  static void sendInvite_blankBaseUrlReturnsStaffError() {
    RecordingSender s = useSenders();
    AlumniInviteInvocable.setBaseUrlForTest('');
    Alumni__c a = makeAlumnus(
      '(303) 555-0203',
      'a3@example.com',
      false,
      'Text'
    );

    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, null) }
    );

    Assert.isFalse(out[0].success);
    Assert.isTrue(out[0].message.contains('site address'), out[0].message);
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id],
      'no invite created'
    );
    Assert.areEqual(0, s.urls.size());
  }

  @IsTest
  static void sendInvite_optedOutAlumnusReturnsNeutralErrorAndNoInvite() {
    RecordingSender s = useSenders();
    Alumni__c a = makeAlumnus('(303) 555-0204', null, true, 'Text');

    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, 'SMS') }
    );

    Assert.isFalse(out[0].success);
    Assert.isTrue(out[0].message.contains('opted out'), out[0].message);
    Assert.isFalse(
      out[0].message.toLowerCase().contains('treatment') ||
      out[0].message.toLowerCase().contains('recovery')
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
    );
    Assert.areEqual(0, s.urls.size());
    Assert.areEqual(
      'Not invited',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
  }

  @IsTest
  static void sendInvite_smsDisabledReturnsStaffError() {
    AlumniInviteInvocable.setBaseUrlForTest('https://example.test/connect');
    AlumniCtmSmsSender.smsEnabledOverride = false;
    Alumni__c a = makeAlumnus('(303) 555-0205', null, false, 'Text');

    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, 'SMS') }
    );

    Assert.isFalse(out[0].success);
    Assert.isTrue(
      out[0].message.contains('SMS is not enabled'),
      out[0].message
    );
    Assert.areEqual(
      'Not invited',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id],
      'no orphan Pending invite'
    );
  }

  @IsTest
  static void ctmSender_whenEnabledQueuesTextThroughExistingCtmService() {
    AlumniCtmSmsSender.smsEnabledOverride = true;
    Test.setMock(HttpCalloutMock.class, new CtmMock());
    Alumni__c a = makeAlumnus('(303) 555-0206', null, false, 'Text');
    Test.startTest();
    new AlumniCtmSmsSender()
      .send(a, 'SMS', 'https://example.test/connect/start#t=abc');
    Test.stopTest();
    Assert.areEqual(1, ctmCalls, 'one mocked CTM call, no real callout');
  }

  private static Integer ctmCalls = 0;

  private class CtmMock implements HttpCalloutMock {
    public HttpResponse respond(HttpRequest r) {
      ctmCalls++;
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      res.setBody('{"id":"m1","status":"sent"}');
      return res;
    }
  }

  @IsTest
  static void sendInvite_linkUsesFragmentAndNeverStoresRawToken() {
    RecordingSender s = useSenders();
    Alumni__c a = makeAlumnus(
      '(303) 555-0207',
      'a7@example.com',
      false,
      'Email'
    );

    AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Email') }
    );

    String url = s.urls[0];
    Assert.isTrue(url.startsWith('https://example.test/connect/start#t='), url);
    String raw = url.substringAfter('#t=');
    Assert.areEqual(43, raw.length());
    Assert.isFalse(url.contains('?'), 'token only in the fragment');
    Alumni_Invite__c inv = [
      SELECT Token_Hash__c
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id
    ];
    Assert.areEqual(AlumniTokenService.hash(raw), inv.Token_Hash__c);
    for (App_Audit_Event__c e : [
      SELECT Metadata_JSON__c
      FROM App_Audit_Event__c
      WITH SYSTEM_MODE
    ]) {
      Assert.isFalse(
        e.Metadata_JSON__c.contains(raw),
        'raw token never audited'
      );
    }
  }

  @IsTest
  static void sendInvite_manualReturnsLinkOnceAndSendsNothing() {
    RecordingSender s = useSenders();
    Alumni__c a = makeAlumnus(null, null, false, null);

    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Manual') }
    );

    Assert.isTrue(out[0].success, out[0].message);
    Assert.isTrue(
      out[0].manualLink.startsWith('https://example.test/connect/start#t=')
    );
    Assert.areEqual(0, s.urls.size());
    Assert.areEqual(
      'Invited',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
  }

  @IsTest
  static void sendInvite_activeAlumnusStatusIsNotDowngraded() {
    useSenders();
    Alumni__c a = makeAlumnus(
      '(303) 555-0209',
      'a9@example.com',
      false,
      'Email'
    );
    a.App_Status__c = 'Active';
    update a;
    AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Email') }
    );
    Assert.areEqual(
      'Active',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
  }

  @IsTest
  static void sendInvite_batchOverCapReturnsMessage() {
    useSenders();
    List<AlumniInviteInvocable.Request> reqs = new List<AlumniInviteInvocable.Request>();
    for (Integer i = 0; i < AlumniInviteInvocable.MAX_BATCH + 1; i++) {
      reqs.add(
        req(
          makeAlumnus(
              '(303) 555-05' + String.valueOf(10 + i),
              null,
              false,
              null
            )
            .Id,
          null
        )
      );
    }
    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      reqs
    );
    Assert.areEqual(reqs.size(), out.size());
    for (AlumniInviteInvocable.Result r : out) {
      Assert.isFalse(r.success);
      Assert.isTrue(
        r.message.contains('at most ' + AlumniInviteInvocable.MAX_BATCH),
        r.message
      );
    }
  }

  @IsTest
  static void sendInvite_batchWithinCapSucceedsForEach() {
    useSenders();
    List<AlumniInviteInvocable.Request> reqs = new List<AlumniInviteInvocable.Request>();
    for (Integer i = 0; i < AlumniInviteInvocable.MAX_BATCH; i++) {
      Alumni__c a = makeAlumnus(
        '(303) 555-03' + String.valueOf(10 + i),
        'b' + i + '@example.com',
        false,
        'Email'
      );
      reqs.add(req(a.Id, null));
    }
    Test.startTest();
    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      reqs
    );
    Test.stopTest();
    for (AlumniInviteInvocable.Result r : out) {
      Assert.isTrue(r.success, r.message);
    }
  }

  @IsTest
  static void emailSender_usesNeutralSubjectAndBodyAndRequiresAddress() {
    Alumni__c a = makeAlumnus(
      '(303) 555-0211',
      'e1@example.com',
      false,
      'Email'
    );
    Test.startTest();
    try {
      new AlumniEmailSender()
        .send(a, 'Email', 'https://example.test/connect/start#t=abc');
    } catch (AlumniAppException e) {
      // Sandboxes with system-only email deliverability reject non-staff recipients.
      Assert.areEqual('SEND_FAILED', e.getMessage());
    }
    Integer sent = Limits.getEmailInvocations();
    Test.stopTest();
    Assert.areEqual(1, sent);
    Assert.areEqual('Your Intrepid Connect link', AlumniEmailSender.SUBJECT);
    Assert.areEqual(
      'Your Intrepid Connect link: https://x/start#t=abc',
      AlumniEmailSender.body('https://x/start#t=abc')
    );
    String code;
    try {
      new AlumniEmailSender().send(new Alumni__c(), 'Email', 'u');
    } catch (AlumniAppException e) {
      code = e.getMessage();
    }
    Assert.areEqual('NO_CONTACT_METHOD', code);
  }

  private class BoomSender implements AlumniMessageSender {
    public void send(Alumni__c alumnus, String channel, String url) {
      throw new BoomException('boom');
    }
  }
  private class BoomException extends Exception {
  }

  private class FailingCtmMock implements HttpCalloutMock {
    public HttpResponse respond(HttpRequest r) {
      HttpResponse res = new HttpResponse();
      res.setStatusCode(500);
      res.setBody('error');
      return res;
    }
  }

  private static Id inviteIdFor(Id alumniId) {
    List<Alumni_Invite__c> l = [
      SELECT Id
      FROM Alumni_Invite__c
      WHERE Alumni__c = :alumniId
      ORDER BY CreatedDate DESC, Id DESC
      LIMIT 1
    ];
    return l.isEmpty() ? null : l[0].Id;
  }

  private static Integer auditCount(String type) {
    return [
      SELECT COUNT()
      FROM App_Audit_Event__c
      WHERE Event_Type__c = :type
      WITH SYSTEM_MODE
    ];
  }

  @IsTest
  static void sendInvite_userWithoutAccessGetsErrorAndNoInvite() {
    RecordingSender s = useSenders();
    Alumni__c a = makeAlumnus(
      '(303) 555-0401',
      'n1@example.com',
      false,
      'Email'
    );
    User u = new User(
      Alias = 'noacc',
      Email = 'noacc@example.com',
      Username = 'noacc' + System.currentTimeMillis() + '@example.com.test',
      LastName = 'NoAccess',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      TimeZoneSidKey = 'America/Denver',
      ProfileId = [
        SELECT Id
        FROM Profile
        WHERE Name = 'Minimum Access - Salesforce'
        LIMIT 1
      ]
      .Id
    );
    insert u;
    List<AlumniInviteInvocable.Result> out;
    System.runAs(u) {
      out = AlumniInviteInvocable.sendInvite(
        new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Email') }
      );
    }
    Assert.isFalse(out[0].success);
    Assert.isTrue(
      out[0].message.contains('could not be found'),
      out[0].message
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
    );
    Assert.areEqual(0, s.urls.size());
  }

  @IsTest
  static void sendInvite_nonExistentIdGetsNeutralError() {
    useSenders();
    Alumni__c a = makeAlumnus(
      '(303) 555-0402',
      'n2@example.com',
      false,
      'Email'
    );
    Id missing = a.Id;
    delete a;
    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(missing, null) }
    );
    Assert.isFalse(out[0].success);
  }

  @IsTest
  static void sendInvite_smsReportsQueuedNotSent() {
    AlumniInviteInvocable.setBaseUrlForTest('https://example.test/connect');
    AlumniCtmSmsSender.smsEnabledOverride = true;
    Test.setMock(HttpCalloutMock.class, new CtmMock());
    Alumni__c a = makeAlumnus('(303) 555-0403', null, false, 'Text');
    Test.startTest();
    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, null) }
    );
    Test.stopTest();
    Assert.isTrue(out[0].success, out[0].message);
    Assert.areEqual(
      'Text queued. Check the audit trail or CTM if it does not arrive.',
      out[0].message
    );
    Assert.areEqual(
      1,
      auditCount('ALUMNI_APP_INVITE_SMS_SENT'),
      'queued job ran and audited'
    );
  }

  @IsTest
  static void job_success_auditsSentAfterSend() {
    Test.setMock(HttpCalloutMock.class, new CtmMock());
    Alumni__c a = makeAlumnus('(303) 555-0404', null, false, 'Text');
    Test.startTest();
    new AlumniCtmSmsJob(
        a.Id,
        inviteIdFor(a.Id),
        a.Phone_Number__c,
        'Your Intrepid Connect link: https://x/start#t=abc'
      )
      .execute(null);
    Test.stopTest();
    Assert.areEqual(1, auditCount('ALUMNI_APP_INVITE_SMS_SENT'));
    Assert.areEqual(0, auditCount('ALUMNI_APP_INVITE_SMS_FAILED'));
  }

  @IsTest
  static void job_failure_revokesPendingInviteAndAudits() {
    AlumniInviteInvocable.setBaseUrlForTest('https://example.test/connect');
    Alumni__c a = makeAlumnus('(303) 555-0405', null, false, 'Text');
    AlumniTokenService.createInvite(a.Id, 'SMS');
    Test.setMock(HttpCalloutMock.class, new FailingCtmMock());
    Test.startTest();
    new AlumniCtmSmsJob(
        a.Id,
        inviteIdFor(a.Id),
        a.Phone_Number__c,
        'Your Intrepid Connect link: https://x/start#t=abc'
      )
      .execute(null);
    Test.stopTest();
    Assert.areEqual(
      'Revoked',
      [SELECT Status__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id].Status__c
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_INVITE_SMS_FAILED'));
    Assert.areEqual(0, auditCount('ALUMNI_APP_INVITE_SMS_SENT'));
  }

  @IsTest
  static void job_optedOutAtSendTime_skipsAndRevokes() {
    Alumni__c a = makeAlumnus('(303) 555-0406', null, false, 'Text');
    AlumniTokenService.createInvite(a.Id, 'SMS');
    a.SMS_Opt_Out__c = true;
    update a;
    Test.setMock(HttpCalloutMock.class, new CtmMock());
    ctmCalls = 0;
    Test.startTest();
    new AlumniCtmSmsJob(
        a.Id,
        inviteIdFor(a.Id),
        a.Phone_Number__c,
        'Your Intrepid Connect link: https://x/start#t=abc'
      )
      .execute(null);
    Test.stopTest();
    Assert.areEqual(0, ctmCalls, 'no CTM call');
    Assert.areEqual(1, auditCount('ALUMNI_APP_INVITE_SMS_SKIPPED'));
    Assert.areEqual(
      'Revoked',
      [SELECT Status__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id].Status__c
    );
  }

  @IsTest
  static void sendInvite_duplicateIdsCountOnceAndCreateOneInvite() {
    RecordingSender s = useSenders();
    Alumni__c a = makeAlumnus(
      '(303) 555-0407',
      'd1@example.com',
      false,
      'Email'
    );
    List<AlumniInviteInvocable.Request> reqs = new List<AlumniInviteInvocable.Request>();
    for (Integer i = 0; i < AlumniInviteInvocable.MAX_BATCH + 2; i++) {
      reqs.add(req(a.Id, 'Email'));
    }
    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      reqs
    );
    Assert.areEqual(reqs.size(), out.size());
    Assert.isTrue(out[0].success, out[0].message);
    Assert.areEqual(1, s.urls.size(), 'one send');
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Alumni_Invite__c
        WHERE Alumni__c = :a.Id AND Status__c = 'Pending'
      ]
    );
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
    );
  }

  @IsTest
  static void sendInvite_unexpectedExceptionIsPerRecordNotWholeBatch() {
    AlumniInviteInvocable.setBaseUrlForTest('https://example.test/connect');
    AlumniInviteInvocable.emailSenderOverride = new BoomSender();
    Alumni__c a = makeAlumnus(
      '(303) 555-0408',
      'x1@example.com',
      false,
      'Email'
    );
    Alumni__c b = makeAlumnus(null, null, false, null);
    List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{
        req(a.Id, 'Email'),
        req(b.Id, 'Manual')
      }
    );
    Assert.isFalse(out[0].success);
    Assert.areEqual('The link could not be created.', out[0].message);
    Assert.isTrue(out[1].success, 'second record still processed');
  }

  @IsTest
  static void sendInvite_insecureOrMalformedBaseUrlIsRefused() {
    RecordingSender s = useSenders();
    Alumni__c a = makeAlumnus(
      '(303) 555-0409',
      'u1@example.com',
      false,
      'Email'
    );
    for (
      String bad : new List<String>{
        'http://example.test/connect',
        'https://example.test/c?x=1',
        'https://example.test/c#f',
        'https://',
        'ftp://a.b',
        'https://a b.test'
      }
    ) {
      AlumniInviteInvocable.setBaseUrlForTest(bad);
      List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(
        new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Email') }
      );
      Assert.isFalse(out[0].success, bad);
      Assert.isTrue(
        out[0].message.contains('not valid'),
        bad + ': ' + out[0].message
      );
    }
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]
    );
    Assert.areEqual(0, s.urls.size());
  }

  @IsTest
  static void sendInvite_baseUrlTrailingSlashStripped() {
    RecordingSender s = useSenders();
    AlumniInviteInvocable.setBaseUrlForTest('  https://example.test/connect/ ');
    Alumni__c a = makeAlumnus(
      '(303) 555-0410',
      'u2@example.com',
      false,
      'Email'
    );
    AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Email') }
    );
    Assert.isTrue(
      s.urls[0].startsWith('https://example.test/connect/start#t='),
      s.urls[0]
    );
  }

  @IsTest
  static void job_failureAfterNewerInviteExists_revokesOnlyItsOwnInvite() {
    Alumni__c a = makeAlumnus(
      '(303) 555-0601',
      'j1@example.com',
      false,
      'Text'
    );
    AlumniTokenService.createInvite(a.Id, 'SMS');
    Id smsInvite = inviteIdFor(a.Id);
    AlumniTokenService.createInvite(a.Id, 'Email'); // supersedes (revokes) the SMS invite
    Id newer = inviteIdFor(a.Id);
    Assert.areNotEqual(smsInvite, newer);
    Test.setMock(HttpCalloutMock.class, new FailingCtmMock());
    Test.startTest();
    new AlumniCtmSmsJob(
        a.Id,
        smsInvite,
        a.Phone_Number__c,
        'Your Intrepid Connect link: https://x/start#t=abc'
      )
      .execute(null);
    Test.stopTest();
    Assert.areEqual(
      'Pending',
      [SELECT Status__c FROM Alumni_Invite__c WHERE Id = :newer].Status__c,
      'newer link untouched'
    );
    Assert.areEqual(
      'Revoked',
      [SELECT Status__c FROM Alumni_Invite__c WHERE Id = :smsInvite].Status__c
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_INVITE_SMS_FAILED'));
  }

  @IsTest
  static void job_optOutSkipAfterNewerInviteExists_leavesNewerInvitePending() {
    Alumni__c a = makeAlumnus(
      '(303) 555-0602',
      'j2@example.com',
      false,
      'Text'
    );
    AlumniTokenService.createInvite(a.Id, 'SMS');
    Id smsInvite = inviteIdFor(a.Id);
    AlumniTokenService.createInvite(a.Id, 'Manual');
    Id newer = inviteIdFor(a.Id);
    a.SMS_Opt_Out__c = true;
    update a;
    Test.setMock(HttpCalloutMock.class, new CtmMock());
    Test.startTest();
    new AlumniCtmSmsJob(
        a.Id,
        smsInvite,
        a.Phone_Number__c,
        'Your Intrepid Connect link: https://x/start#t=abc'
      )
      .execute(null);
    Test.stopTest();
    Assert.areEqual(
      'Pending',
      [SELECT Status__c FROM Alumni_Invite__c WHERE Id = :newer].Status__c
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_INVITE_SMS_SKIPPED'));
  }

  @IsTest
  static void sendInvite_staffPermissionSetUserWithRecordAccessPassesVisibilityCheck() {
    useSenders();
    User u = new User(
      Alias = 'stf',
      Email = 'stf@example.com',
      Username = 'stf' + System.currentTimeMillis() + '@example.com.test',
      LastName = 'Staff',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US',
      LocaleSidKey = 'en_US',
      TimeZoneSidKey = 'America/Denver',
      ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1]
      .Id
    );
    insert u;
    System.runAs(new User(Id = UserInfo.getUserId())) {
      // avoids MIXED_DML with setup objects
      insert new PermissionSetAssignment(
        AssigneeId = u.Id,
        PermissionSetId = [
          SELECT Id
          FROM PermissionSet
          WHERE Name = 'Alumni_App_Staff'
        ]
        .Id
      );
    }
    Alumni__c a = makeAlumnus(
      '(303) 555-0603',
      'j3@example.com',
      false,
      'Email'
    );
    a.OwnerId = u.Id; // access through ownership; the permission set supplies object Read
    update a;
    List<AlumniInviteInvocable.Result> out;
    System.runAs(u) {
      out = AlumniInviteInvocable.sendInvite(
        new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Email') }
      );
    }
    Assert.isTrue(out[0].success, out[0].message);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id],
      'visibility passed, invite created'
    );
  }

  @IsTest
  static void staffPermissionSetCannotCreateInvitesDirectly() {
    // Permission set records are queryable; ObjectPermissions is the stored form of the metadata flag.
    List<ObjectPermissions> perms = [
      SELECT PermissionsCreate
      FROM ObjectPermissions
      WHERE
        Parent.Name = 'Alumni_App_Staff'
        AND SobjectType = 'Alumni_Invite__c'
    ];
    Assert.areEqual(1, perms.size());
    Assert.isFalse(
      perms[0].PermissionsCreate,
      'staff create invites only through the invocable'
    );
  }

  @IsTest
  static void staffPermissionSet_inviteSecurityFieldsAndCheckInsAreReadOnly() {
    // Staff must not re-arm links, reset the lockout counter, or create/edit alumni-reported check-ins.
    for (FieldPermissions fp : [
      SELECT Field, PermissionsRead, PermissionsEdit
      FROM FieldPermissions
      WHERE
        Parent.Name = 'Alumni_App_Staff'
        AND (Field IN (
          'Alumni_Invite__c.Status__c',
          'Alumni_Invite__c.Expires_At__c',
          'Alumni_Invite__c.Failed_Attempts__c'
        )
        OR SobjectType = 'Alumni_Check_In__c')
    ]) {
      Assert.isTrue(fp.PermissionsRead, fp.Field + ' readable');
      Assert.isFalse(fp.PermissionsEdit, fp.Field + ' must be read-only');
    }
    ObjectPermissions op = [
      SELECT
        PermissionsRead,
        PermissionsCreate,
        PermissionsEdit,
        PermissionsDelete
      FROM ObjectPermissions
      WHERE
        Parent.Name = 'Alumni_App_Staff'
        AND SobjectType = 'Alumni_Check_In__c'
    ];
    Assert.isTrue(op.PermissionsRead);
    Assert.isFalse(
      op.PermissionsCreate || op.PermissionsEdit || op.PermissionsDelete,
      'check-ins read-only for staff'
    );
    Assert.areEqual(
      3,
      [
        SELECT COUNT()
        FROM FieldPermissions
        WHERE
          Parent.Name = 'Alumni_App_Staff'
          AND Field IN (
            'Alumni_Invite__c.Status__c',
            'Alumni_Invite__c.Expires_At__c',
            'Alumni_Invite__c.Failed_Attempts__c'
          )
          AND PermissionsRead = TRUE
      ],
      'staff can still read invite status, expiry and attempts'
    );
  }
}
