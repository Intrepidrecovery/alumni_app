/**
 * Async CTM send for AlumniCtmSmsSender. Failures are audited without the message text or token.
 * Never calls CTM unless AlumniCtmSmsSender enqueued it (i.e. SMS is enabled).
 */
public with sharing class AlumniCtmSmsJob implements Queueable, Database.AllowsCallouts {
    private Id alumniId;
    private String phone;
    private String text;

    public AlumniCtmSmsJob(Id alumniId, String phone, String text) {
        this.alumniId = alumniId;
        this.phone = phone;
        this.text = text;
    }

    public void execute(QueueableContext ctx) {
        List<Alumni__c> rows = [
            SELECT Id, Phone_Number__c, SMS_Opt_Out__c FROM Alumni__c WHERE Id = :alumniId WITH SYSTEM_MODE LIMIT 1
        ];
        if (rows.isEmpty() || rows[0].SMS_Opt_Out__c || String.isBlank(rows[0].Phone_Number__c)) {
            revokePending();
            AlumniAuditService.log(alumniId, 'INVITE_SMS_SKIPPED', rows.isEmpty() ? 'reason=missing' : (rows[0].SMS_Opt_Out__c ? 'reason=opted_out' : 'reason=no_phone'));
            return;
        }
        Boolean sent = false;
        String failType;
        try {
            CTMService.sendSms(rows[0].Phone_Number__c, text);
            sent = true;
        } catch (Exception e) {
            failType = e.getTypeName();
        }
        if (sent) {
            AlumniAuditService.log(alumniId, 'INVITE_SMS_SENT', 'channel=SMS');
        } else {
            revokePending();
            AlumniAuditService.log(alumniId, 'INVITE_SMS_FAILED', 'type=' + failType);
        }
    }

    /** An unsent link must not sit Pending. Only the newest invite can be Pending (createInvite revokes earlier ones). */
    private void revokePending() {
        List<Alumni_Invite__c> pending = [
            SELECT Id FROM Alumni_Invite__c WHERE Alumni__c = :alumniId AND Status__c = 'Pending' WITH SYSTEM_MODE
        ];
        for (Alumni_Invite__c i : pending) {
            i.Status__c = 'Revoked';
        }
        if (!pending.isEmpty()) {
            Database.update(pending, AccessLevel.SYSTEM_MODE);
        }
    }
}
