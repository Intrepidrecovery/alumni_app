/**
 * Staff action: create a personal-link invite and send it. Launched from the Send_Alumni_App_Link
 * flow. Without sharing because staff do not have Create on Alumni_Invite__c (permission set
 * Alumni_App_Staff); all DML here and in AlumniTokenService is explicit SYSTEM_MODE.
 *
 * Limits: AlumniTokenService.createInvite uses about 3 SOQL queries and 3 DML statements per
 * alumnus (alumnus, duplicate-contact check, pending invites; revoke update, invite insert, audit
 * insert). This class adds 1 SOQL and 1 DML per call. Messaging.sendEmail allows only 10 calls per
 * transaction, which is the binding limit, so MAX_BATCH is 10.
 */
public without sharing class AlumniInviteInvocable {

    public static final Integer MAX_BATCH = 10;

    @TestVisible private static AlumniMessageSender emailSenderOverride;
    @TestVisible private static AlumniMessageSender smsSenderOverride;
    @TestVisible private static Boolean baseUrlOverridden = false;
    @TestVisible private static String baseUrlOverride;

    @TestVisible
    private static void setBaseUrlForTest(String url) {
        baseUrlOverridden = true;
        baseUrlOverride = url;
    }

    public class Request {
        @InvocableVariable(label='Alumni Id' required=true)
        public Id alumniId;
        @InvocableVariable(label='Channel (Auto, Email, SMS or Manual)')
        public String channel;
    }

    public class Result {
        @InvocableVariable public Id alumniId;
        @InvocableVariable public Boolean success;
        @InvocableVariable public String message;
        @InvocableVariable public String channelUsed;
        /** Only set for the Manual channel. Shown once to staff, never stored. */
        @InvocableVariable public String manualLink;
    }

    @InvocableMethod(label='Send Alumni App Link' description='Creates a personal-link invite and sends it to the alumnus.')
    public static List<Result> sendInvite(List<Request> requests) {
        List<Result> out = new List<Result>();
        if (requests == null) {
            return out;
        }
        if (requests.size() > MAX_BATCH) {
            for (Request r : requests) {
                out.add(fail(r.alumniId, 'Send at most ' + MAX_BATCH + ' links at a time. Select fewer alumni and try again.'));
            }
            return out;
        }
        String base = baseUrl();
        Set<Id> ids = new Set<Id>();
        for (Request r : requests) {
            if (r.alumniId != null) {
                ids.add(r.alumniId);
            }
        }
        Map<Id, Alumni__c> byId = new Map<Id, Alumni__c>([
            SELECT Id, Phone_Number__c, Alumni_Email__c, App_Status__c FROM Alumni__c WHERE Id IN :ids WITH SYSTEM_MODE
        ]);
        Map<Id, Alumni__c> toUpdate = new Map<Id, Alumni__c>();

        for (Request r : requests) {
            Alumni__c a = byId.get(r.alumniId);
            if (a == null) {
                out.add(fail(r.alumniId, message('ALUMNI_NOT_FOUND')));
                continue;
            }
            if (String.isBlank(base)) {
                out.add(fail(a.Id, 'The site address is not set up yet, so links cannot be sent. Ask an administrator to set the Site Base URL.'));
                continue;
            }
            Result res = new Result();
            res.alumniId = a.Id;
            try {
                String channel = normalizeChannel(r.channel);
                String raw = AlumniTokenService.createInvite(a.Id, channel);
                String used = [
                    SELECT Channel__c FROM Alumni_Invite__c WHERE Token_Hash__c = :AlumniTokenService.hash(raw) WITH SYSTEM_MODE LIMIT 1
                ].Channel__c;
                String url = base + '/start#t=' + raw;
                if (used == 'Manual') {
                    res.manualLink = url;
                } else {
                    sender(used).send(a, used, url);
                }
                res.success = true;
                res.channelUsed = used;
                res.message = used == 'Manual' ? 'Link created. Copy it now; it will not be shown again.' : 'Link sent.';
                if (a.App_Status__c != 'Active') {
                    toUpdate.put(a.Id, new Alumni__c(Id = a.Id, App_Status__c = 'Invited'));
                }
            } catch (AlumniAppException e) {
                res.success = false;
                res.message = message(e.getMessage());
                res.manualLink = null;
            }
            out.add(res);
        }
        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate.values(), AccessLevel.SYSTEM_MODE);
        }
        return out;
    }

    private static String baseUrl() {
        String u;
        if (baseUrlOverridden) {
            u = baseUrlOverride;
        } else {
            Alumni_App_Setting__mdt s = Alumni_App_Setting__mdt.getInstance('Default');
            u = s == null ? null : s.Site_Base_Url__c;
        }
        return String.isBlank(u) ? null : u.trim().removeEnd('/');
    }

    /** Auto / blank means let AlumniTokenService pick from Preferred_Contact_Method__c. */
    private static String normalizeChannel(String c) {
        if (String.isBlank(c) || c.trim().equalsIgnoreCase('Auto')) {
            return null;
        }
        return c.trim();
    }

    private static AlumniMessageSender sender(String channel) {
        if (channel == 'Email') {
            return emailSenderOverride != null ? emailSenderOverride : (AlumniMessageSender) new AlumniEmailSender();
        }
        return smsSenderOverride != null ? smsSenderOverride : (AlumniMessageSender) new AlumniCtmSmsSender();
    }

    private static Result fail(Id alumniId, String msg) {
        Result r = new Result();
        r.alumniId = alumniId;
        r.success = false;
        r.message = msg;
        return r;
    }

    /** Neutral, staff-facing text for the machine codes thrown by the services. */
    private static String message(String code) {
        Map<String, String> m = new Map<String, String>{
            'OPTED_OUT' => 'This person has opted out of text messages. Choose Email or Manual link.',
            'NO_CONTACT_METHOD' => 'There is no phone or email on this record for that channel.',
            'DUPLICATE_CONTACT' => 'Another record shares this phone or email, so no link was sent. Check the contact details.',
            'INVALID_CHANNEL' => 'Choose Auto, Email, SMS or Manual link.',
            'ALUMNI_NOT_FOUND' => 'That record could not be found.',
            'SMS_DISABLED' => 'SMS is not enabled yet. Choose Email or Manual link.',
            'SMS_NOT_IMPLEMENTED' => 'SMS sending is not available. Choose Email or Manual link.',
            'SEND_FAILED' => 'The message could not be sent. Try again or use Manual link.'
        };
        return m.containsKey(code) ? m.get(code) : 'The link could not be created.';
    }
}
