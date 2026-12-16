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
        Set<Id> ids = new Set<Id>();
        for (Request r : requests) {
            if (r.alumniId != null) {
                ids.add(r.alumniId);
            }
        }
        if (ids.size() > MAX_BATCH) {
            for (Request r : requests) {
                out.add(fail(r.alumniId, 'Send at most ' + MAX_BATCH + ' links at a time. Select fewer alumni and try again.'));
            }
            return out;
        }
        String baseRaw = rawBaseUrl();
        String base = validBaseUrl(baseRaw);
        Set<Id> visible = visibleToRunningUser(ids);
        Map<Id, Alumni__c> byId = new Map<Id, Alumni__c>([
            SELECT Id, Phone_Number__c, Alumni_Email__c, App_Status__c, SMS_Opt_Out__c, Preferred_Contact_Method__c
            FROM Alumni__c WHERE Id IN :visible WITH SYSTEM_MODE
        ]);
        Map<Id, Alumni__c> toUpdate = new Map<Id, Alumni__c>();
        Map<Id, Result> done = new Map<Id, Result>();

        for (Request r : requests) {
            if (r.alumniId != null && done.containsKey(r.alumniId)) {
                out.add(done.get(r.alumniId));
                continue;
            }
            Alumni__c a = byId.get(r.alumniId);
            Result res = new Result();
            res.alumniId = r.alumniId;
            if (a == null) {
                res = fail(r.alumniId, message('ALUMNI_NOT_FOUND'));
            } else if (base == null) {
                res = fail(a.Id, String.isBlank(baseRaw)
                    ? 'The site address is not set up yet, so links cannot be sent. Ask an administrator to set the Site Base URL.'
                    : 'The site address is not valid (it must start with https:// and have no ? or #). Ask an administrator to fix the Site Base URL.');
            } else {
                try {
                    String used = AlumniTokenService.resolveChannel(a, normalizeChannel(r.channel));
                    if (used == 'SMS' && smsSenderOverride == null && !AlumniCtmSmsSender.isEnabled()) {
                        throw new AlumniAppException('SMS_DISABLED');
                    }
                    String raw = AlumniTokenService.createInvite(a.Id, used);
                    String url = base + '/start#t=' + raw;
                    if (used == 'Manual') {
                        res.manualLink = url;
                    } else {
                        AlumniMessageSender snd = sender(used);
                        if (snd instanceof AlumniCtmSmsSender) {
                            Id inviteId = [
                                SELECT Id FROM Alumni_Invite__c WHERE Token_Hash__c = :AlumniTokenService.hash(raw) WITH SYSTEM_MODE LIMIT 1
                            ].Id;
                            ((AlumniCtmSmsSender) snd).sendForInvite(a, url, inviteId);
                        } else {
                            snd.send(a, used, url);
                        }
                    }
                    res.success = true;
                    res.channelUsed = used;
                    res.message = used == 'Manual' ? 'Link created. Copy it now; it will not be shown again.'
                        : (used == 'SMS' ? 'Text queued. Check the audit trail or CTM if it does not arrive.' : 'Link sent.');
                    if (a.App_Status__c != 'Active') {
                        toUpdate.put(a.Id, new Alumni__c(Id = a.Id, App_Status__c = 'Invited'));
                    }
                } catch (AlumniAppException e) {
                    res = fail(a.Id, message(e.getMessage()));
                } catch (Exception e) {
                    res = fail(a.Id, message('UNKNOWN'));
                }
            }
            if (r.alumniId != null) {
                done.put(r.alumniId, res);
            }
            out.add(res);
        }
        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate.values(), AccessLevel.SYSTEM_MODE);
        }
        return out;
    }

    /** Ids the running user can read (sharing and object access enforced); inaccessible or missing Ids are dropped. */
    private static Set<Id> visibleToRunningUser(Set<Id> ids) {
        Set<Id> ok = new Set<Id>();
        if (ids.isEmpty()) {
            return ok;
        }
        try {
            for (Alumni__c a : [SELECT Id FROM Alumni__c WHERE Id IN :ids WITH USER_MODE]) {
                ok.add(a.Id);
            }
        } catch (QueryException e) {
            // No read access to the object at all: nothing is visible.
        }
        return ok;
    }

    private static String rawBaseUrl() {
        if (baseUrlOverridden) {
            return baseUrlOverride;
        }
        Alumni_App_Setting__mdt s = Alumni_App_Setting__mdt.getInstance('Default');
        return s == null ? null : s.Site_Base_Url__c;
    }

    /** https only, no whitespace, query or fragment; one trailing slash is stripped. Null when unusable. */
    @TestVisible
    private static String validBaseUrl(String u) {
        if (String.isBlank(u)) {
            return null;
        }
        String t = u.trim();
        if (!t.toLowerCase().startsWith('https://') || t.length() <= 8 || t.contains('?') || t.contains('#')
            || t.containsWhitespace()) {
            return null;
        }
        return t.removeEnd('/');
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
            'UNKNOWN' => 'The link could not be created.',
            'SEND_FAILED' => 'The message could not be sent. Try again or use Manual link.'
        };
        return m.containsKey(code) ? m.get(code) : 'The link could not be created.';
    }
}
