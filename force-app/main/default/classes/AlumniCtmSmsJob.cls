/**
 * Async CTM send for AlumniCtmSmsSender. Failures are audited without the message text or token.
 * Never calls CTM unless AlumniCtmSmsSender enqueued it (i.e. SMS is enabled).
 */
public with sharing class AlumniCtmSmsJob implements Queueable, Database.AllowsCallouts {
    private Id alumniId;
    private Id inviteId;
    private String phone;
    private String text;

    public AlumniCtmSmsJob(Id alumniId, Id inviteId, String phone, String text) {
        this.alumniId = alumniId;
        this.inviteId = inviteId;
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

    /** Revokes ONLY the invite this job was queued for, and only if it is still Pending. Never touches other invites. */
    private void revokePending() {
        if (inviteId == null) {
            return;
        }
        List<Alumni_Invite__c> own = [
            SELECT Id FROM Alumni_Invite__c WHERE Id = :inviteId AND Status__c = 'Pending' WITH SYSTEM_MODE
        ];
        for (Alumni_Invite__c i : own) {
            i.Status__c = 'Revoked';
        }
        if (!own.isEmpty()) {
            Database.update(own, AccessLevel.SYSTEM_MODE);
        }
    }
}
