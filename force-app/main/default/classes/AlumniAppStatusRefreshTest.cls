@IsTest
private class AlumniAppStatusRefreshTest {
  private static Alumni__c seed(
    String phone,
    Datetime login,
    Date checkIn,
    String status
  ) {
    Alumni__c a = new Alumni__c(
      Phone_Number__c = phone,
      App_Status__c = status,
      Last_App_Login__c = login,
      App_Last_Check_In__c = checkIn
    );
    insert a;
    return a;
  }

  // The scheduled flow Alumni_App_Status_Refresh cannot be started from Apex, so the
  // test drives the subflow it delegates to (Alumni_App_Status_Compute) with the same inputs.
  private static String computeFor(Alumni__c a) {
    Alumni__c r = [
      SELECT App_Status__c, Last_App_Login__c, App_Last_Check_In__c
      FROM Alumni__c
      WHERE Id = :a.Id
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

  @IsTest
  static void statusFollowsDaysSinceActivity() {
    Datetime now = Datetime.now();
    Alumni__c d3 = seed('(720) 555-0201', now.addDays(-3), null, 'Invited');
    Alumni__c d10 = seed('(720) 555-0202', now.addDays(-10), null, 'Active');
    Alumni__c d30 = seed(
      '(720) 555-0203',
      null,
      Date.today().addDays(-30),
      'Active'
    );
    Alumni__c checkInWins = seed(
      '(720) 555-0204',
      now.addDays(-30),
      Date.today().addDays(-2),
      'Inactive'
    );
    Alumni__c invited = seed('(720) 555-0205', null, null, 'Invited');
    Alumni__c revoked = seed(
      '(720) 555-0206',
      now.addDays(-1),
      null,
      'Revoked'
    );

    Assert.areEqual('Active', computeFor(d3), '3 days');
    Assert.areEqual('Lapsing', computeFor(d10), '10 days');
    Assert.areEqual('Inactive', computeFor(d30), '30 days');
    Assert.areEqual(
      'Active',
      computeFor(checkInWins),
      'most recent of login and check-in'
    );
    Assert.areEqual(
      'Invited',
      computeFor(invited),
      'no activity stays Invited'
    );
    Assert.areEqual(
      'Revoked',
      computeFor(revoked),
      'Revoked is never overwritten'
    );
  }
}
