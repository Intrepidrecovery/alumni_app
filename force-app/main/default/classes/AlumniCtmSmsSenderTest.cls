/**
 * Focused tests for AlumniCtmSmsSender's guard paths. SMS stays disabled in the org; nothing here
 * enqueues a job or makes a callout (every path that could send throws before enqueueJob).
 */
@IsTest
private class AlumniCtmSmsSenderTest {
  private static Integer queuedJobs() {
    return [
      SELECT COUNT()
      FROM AsyncApexJob
      WHERE ApexClass.Name = 'AlumniCtmSmsJob'
    ];
  }

  private static String errorOf(Alumni__c a, String channel, Boolean viaSend) {
    try {
      if (viaSend) {
        new AlumniCtmSmsSender().send(a, channel, 'https://example.test/x');
      } else {
        new AlumniCtmSmsSender()
          .sendForInvite(a, 'https://example.test/x', null);
      }
    } catch (AlumniAppException e) {
      return e.getMessage();
    }
    return null;
  }

  @IsTest
  static void isEnabled_readsTheSettingWhenNotOverridden() {
    AlumniCtmSmsSender.smsEnabledOverride = null;
    Alumni_App_Setting__mdt s = Alumni_App_Setting__mdt.getInstance('Default');
    Boolean expected = s != null && s.Sms_Enabled__c == true;
    Assert.areEqual(expected, AlumniCtmSmsSender.isEnabled());
  }

  @IsTest
  static void isEnabled_followsTheTestOverride() {
    AlumniCtmSmsSender.smsEnabledOverride = false;
    Assert.isFalse(AlumniCtmSmsSender.isEnabled());
    AlumniCtmSmsSender.smsEnabledOverride = true;
    Assert.isTrue(AlumniCtmSmsSender.isEnabled());
  }

  @IsTest
  static void disabled_refusesBeforeAnythingIsQueued() {
    AlumniCtmSmsSender.smsEnabledOverride = false;
    Alumni__c a = new Alumni__c(Phone_Number__c = '555-010-0199');
    Assert.areEqual('SMS_DISABLED', errorOf(a, 'SMS', true));
    Assert.areEqual('SMS_DISABLED', errorOf(a, 'SMS', false));
    Assert.areEqual(0, queuedJobs(), 'nothing queued while disabled');
  }

  @IsTest
  static void enabled_withoutAPhoneOrAlumnusRefuses() {
    AlumniCtmSmsSender.smsEnabledOverride = true;
    Assert.areEqual('NO_CONTACT_METHOD', errorOf(null, 'SMS', false));
    Assert.areEqual(
      'NO_CONTACT_METHOD',
      errorOf(new Alumni__c(Phone_Number__c = '  '), 'SMS', true)
    );
    Assert.areEqual(
      'NO_CONTACT_METHOD',
      errorOf(new Alumni__c(), 'SMS', false)
    );
    Assert.areEqual(0, queuedJobs(), 'nothing queued without a phone');
  }
}
