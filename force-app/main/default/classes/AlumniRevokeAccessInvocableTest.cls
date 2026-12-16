@IsTest
private class AlumniRevokeAccessInvocableTest {
  private static final Date DOB = Date.newInstance(1990, 4, 12);

  private static Alumni__c makeAlumnus() {
    Alumni__c a = new Alumni__c(
      Alumni_First_Name__c = 'ZZ Revoke',
      Patient_DOB__c = DOB
    );
    insert a;
    return a;
  }

  private static AlumniRevokeAccessInvocable.Request req(Id id) {
    AlumniRevokeAccessInvocable.Request r = new AlumniRevokeAccessInvocable.Request();
    r.alumniId = id;
    return r;
  }

  /** Signed-in (verified) session token for the alumnus. */
  private static String signIn(Alumni__c a) {
    AlumniAppController.SessionResult s = AlumniAppController.redeemLink(
      AlumniTokenService.createInvite(a.Id, 'Manual')
    );
    Assert.isTrue(s.ok);
    Assert.isTrue(AlumniAppController.confirmIdentity(s.sessionToken, DOB).ok);
    return s.sessionToken;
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
  static void revoke_endsSessionsAndPendingInvitesSetsStatusAndAudits() {
    Alumni__c a = makeAlumnus();
    String session = signIn(a);
    String pendingLink = AlumniTokenService.createInvite(a.Id, 'Manual');

    Test.startTest();
    List<AlumniRevokeAccessInvocable.Result> out = AlumniRevokeAccessInvocable.revokeAccess(
      new List<AlumniRevokeAccessInvocable.Request>{ req(a.Id) }
    );
    Test.stopTest();

    Assert.isTrue(out[0].success, out[0].message);
    Assert.areEqual(
      'Revoked',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Alumni_App_Session__c
        WHERE Alumni__c = :a.Id AND Revoked__c = FALSE
      ]
    );
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Alumni_Invite__c
        WHERE Alumni__c = :a.Id AND Status__c = 'Pending'
      ]
    );
    Assert.areEqual(1, auditCount('ALUMNI_APP_APP_ACCESS_REVOKED'));
    Assert.areEqual(
      AlumniAppController.SESSION_INVALID,
      AlumniAppController.getHome(session).error
    );
    Assert.isFalse(
      AlumniAppController.redeemLink(pendingLink).ok,
      'pending link no longer works'
    );
  }

  @IsTest
  static void revoke_userWithoutRecordAccessIsRefused() {
    Alumni__c a = makeAlumnus();
    User u = new User(
      Alias = 'noacc',
      Email = 'noacc@example.com',
      Username = 'noaccrv' + System.currentTimeMillis() + '@example.com.test',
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
    List<AlumniRevokeAccessInvocable.Result> out;
    System.runAs(u) {
      out = AlumniRevokeAccessInvocable.revokeAccess(
        new List<AlumniRevokeAccessInvocable.Request>{ req(a.Id) }
      );
    }
    Assert.isFalse(out[0].success);
    Assert.areNotEqual(
      'Revoked',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c
    );
  }

  @IsTest
  static void revoke_nullAndDuplicateRequests() {
    Alumni__c a = makeAlumnus();
    List<AlumniRevokeAccessInvocable.Result> out = AlumniRevokeAccessInvocable.revokeAccess(
      new List<AlumniRevokeAccessInvocable.Request>{
        req(a.Id),
        req(a.Id),
        req(null)
      }
    );
    Assert.areEqual(3, out.size());
    Assert.isTrue(out[0].success);
    Assert.isTrue(out[1].success);
    Assert.isFalse(out[2].success);
    Assert.areEqual(
      1,
      auditCount('ALUMNI_APP_APP_ACCESS_REVOKED'),
      'duplicate Id revoked once'
    );
    Assert.areEqual(0, AlumniRevokeAccessInvocable.revokeAccess(null).size());
  }

  @IsTest
  static void revokedAlumnus_cannotBeReinvitedUntilStaffClearStatus() {
    Alumni__c a = makeAlumnus();
    AlumniRevokeAccessInvocable.revokeAccess(
      new List<AlumniRevokeAccessInvocable.Request>{ req(a.Id) }
    );

    try {
      AlumniTokenService.createInvite(a.Id, 'Manual');
      Assert.fail('invite must be refused while Revoked');
    } catch (AlumniAppException e) {
      Assert.areEqual('ACCESS_REVOKED', e.getMessage());
    }
    AlumniInviteInvocable.setBaseUrlForTest('https://example.test/connect');
    AlumniInviteInvocable.Request ir = new AlumniInviteInvocable.Request();
    ir.alumniId = a.Id;
    ir.channel = 'Manual';
    List<AlumniInviteInvocable.Result> sent = AlumniInviteInvocable.sendInvite(
      new List<AlumniInviteInvocable.Request>{ ir }
    );
    Assert.isFalse(sent[0].success);
    Assert.isTrue(sent[0].message.contains('Revoked'), sent[0].message);
    Assert.areEqual(
      'Revoked',
      [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c,
      'status not overwritten'
    );
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Alumni_Invite__c
        WHERE Alumni__c = :a.Id AND Status__c = 'Pending'
      ]
    );

    // Staff decision: clear the status by hand, then a new link works again.
    update new Alumni__c(Id = a.Id, App_Status__c = 'Invited');
    String session = signIn(a);
    Assert.isTrue(AlumniAppController.getHome(session).ok);
  }
}
