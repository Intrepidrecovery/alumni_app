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
        try {
            CTMService.sendSms(phone, text);
            AlumniAuditService.log(alumniId, 'INVITE_SMS_SENT', 'channel=SMS');
        } catch (Exception e) {
            AlumniAuditService.log(alumniId, 'INVITE_SMS_FAILED', 'type=' + e.getTypeName());
        }
    }
}
