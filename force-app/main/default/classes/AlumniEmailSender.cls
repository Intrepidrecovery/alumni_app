/**
 * Sends the neutral link email to Alumni__c.Alumni_Email__c only. No names, no treatment or
 * recovery wording. Messaging.sendEmail is limited to 10 calls per transaction, which is why
 * AlumniInviteInvocable caps its batch size.
 */
public with sharing class AlumniEmailSender implements AlumniMessageSender {

    public static final String SUBJECT = 'Your Intrepid Connect link';

    public static String body(String url) {
        return 'Your Intrepid Connect link: ' + url;
    }

    public void send(Alumni__c alumnus, String channel, String url) {
        if (alumnus == null || String.isBlank(alumnus.Alumni_Email__c)) {
            throw new AlumniAppException('NO_CONTACT_METHOD');
        }
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ alumnus.Alumni_Email__c });
        m.setSubject(SUBJECT);
        m.setPlainTextBody(body(url));
        m.setSaveAsActivity(false);
        m.setUseSignature(false);
        List<Messaging.SendEmailResult> res = Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ m }, false);
        if (!res.isEmpty() && !res[0].isSuccess()) {
            throw new AlumniAppException('SEND_FAILED');
        }
    }
}
