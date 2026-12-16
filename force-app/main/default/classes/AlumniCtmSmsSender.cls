/**
 * SMS through the org's existing CTM integration (CTMService.sendSms, which has its own tests).
 * DISABLED unless Alumni_App_Setting__mdt.Default.Sms_Enabled__c is checked.
 *
 * The CTM call is made from a Queueable (AlumniCtmSmsJob) because the invite DML has already
 * happened in the same transaction and Salesforce forbids callouts after uncommitted DML.
 */
public with sharing class AlumniCtmSmsSender implements AlumniMessageSender {

    @TestVisible private static Boolean smsEnabledOverride;

    public static Boolean isEnabled() {
        if (smsEnabledOverride != null) {
            return smsEnabledOverride;
        }
        Alumni_App_Setting__mdt s = Alumni_App_Setting__mdt.getInstance('Default');
        return s != null && s.Sms_Enabled__c == true;
    }

    public void send(Alumni__c alumnus, String channel, String url) {
        sendForInvite(alumnus, url, null);
    }

    /** Preferred entry point: the job revokes exactly this invite if the text cannot be sent. */
    public void sendForInvite(Alumni__c alumnus, String url, Id inviteId) {
        if (!isEnabled()) {
            throw new AlumniAppException('SMS_DISABLED');
        }
        if (alumnus == null || String.isBlank(alumnus.Phone_Number__c)) {
            throw new AlumniAppException('NO_CONTACT_METHOD');
        }
        System.enqueueJob(new AlumniCtmSmsJob(alumnus.Id, inviteId, alumnus.Phone_Number__c, 'Your Intrepid Connect link: ' + url));
    }
}
