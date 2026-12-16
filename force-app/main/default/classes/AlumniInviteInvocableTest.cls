@IsTest
private class AlumniInviteInvocableTest {

    private class RecordingSender implements AlumniMessageSender {
        public List<String> urls = new List<String>();
        public void send(Alumni__c alumnus, String channel, String url) {
            urls.add(url);
        }
    }

    private static Alumni__c makeAlumnus(String phone, String email, Boolean optOut, String pref) {
        Alumni__c a = new Alumni__c(
            Phone_Number__c = phone, Alumni_Email__c = email, SMS_Opt_Out__c = optOut,
            Preferred_Contact_Method__c = pref, Patient_DOB__c = Date.newInstance(1990, 4, 12)
        );
        insert a;
        return a;
    }

    private static AlumniInviteInvocable.Request req(Id id, String channel) {
        AlumniInviteInvocable.Request r = new AlumniInviteInvocable.Request();
        r.alumniId = id;
        r.channel = channel;
        return r;
    }

    private static RecordingSender useSenders() {
        RecordingSender s = new RecordingSender();
        AlumniInviteInvocable.emailSenderOverride = s;
        AlumniInviteInvocable.smsSenderOverride = s;
        AlumniInviteInvocable.setBaseUrlForTest('https://example.test/connect');
        return s;
    }

    @IsTest
    static void sendInvite_createsPendingInviteAndSetsStatusInvited() {
        RecordingSender s = useSenders();
        Alumni__c a = makeAlumnus('(303) 555-0201', 'a1@example.com', false, 'Text');

        Test.startTest();
        List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(new List<AlumniInviteInvocable.Request>{ req(a.Id, null) });
        Test.stopTest();

        Assert.isTrue(out[0].success, out[0].message);
        Assert.areEqual('SMS', out[0].channelUsed, 'Text preference maps to SMS');
        Assert.areEqual(1, s.urls.size());
        Alumni_Invite__c inv = [SELECT Status__c, Channel__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id];
        Assert.areEqual('Pending', inv.Status__c);
        Assert.areEqual('Invited', [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c);
    }

    @IsTest
    static void sendInvite_emailPreferenceUsesEmailChannel() {
        useSenders();
        Alumni__c a = makeAlumnus('(303) 555-0202', 'a2@example.com', false, 'Email');
        List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(new List<AlumniInviteInvocable.Request>{ req(a.Id, null) });
        Assert.areEqual('Email', out[0].channelUsed);
    }

    @IsTest
    static void sendInvite_blankBaseUrlReturnsStaffError() {
        RecordingSender s = useSenders();
        AlumniInviteInvocable.setBaseUrlForTest('');
        Alumni__c a = makeAlumnus('(303) 555-0203', 'a3@example.com', false, 'Text');

        List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(new List<AlumniInviteInvocable.Request>{ req(a.Id, null) });

        Assert.isFalse(out[0].success);
        Assert.isTrue(out[0].message.contains('site address'), out[0].message);
        Assert.areEqual(0, [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id], 'no invite created');
        Assert.areEqual(0, s.urls.size());
    }

    @IsTest
    static void sendInvite_optedOutAlumnusReturnsNeutralErrorAndNoInvite() {
        RecordingSender s = useSenders();
        Alumni__c a = makeAlumnus('(303) 555-0204', null, true, 'Text');

        List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(new List<AlumniInviteInvocable.Request>{ req(a.Id, 'SMS') });

        Assert.isFalse(out[0].success);
        Assert.isTrue(out[0].message.contains('opted out'), out[0].message);
        Assert.isFalse(out[0].message.toLowerCase().contains('treatment') || out[0].message.toLowerCase().contains('recovery'));
        Assert.areEqual(0, [SELECT COUNT() FROM Alumni_Invite__c WHERE Alumni__c = :a.Id]);
        Assert.areEqual(0, s.urls.size());
        Assert.areEqual('Not invited', [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c);
    }

    @IsTest
    static void sendInvite_smsDisabledReturnsStaffError() {
        AlumniInviteInvocable.setBaseUrlForTest('https://example.test/connect');
        AlumniCtmSmsSender.smsEnabledOverride = false;
        Alumni__c a = makeAlumnus('(303) 555-0205', null, false, 'Text');

        List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(new List<AlumniInviteInvocable.Request>{ req(a.Id, 'SMS') });

        Assert.isFalse(out[0].success);
        Assert.isTrue(out[0].message.contains('SMS is not enabled'), out[0].message);
        Assert.areEqual('Not invited', [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c);
    }

    @IsTest
    static void ctmSender_whenEnabledQueuesTextThroughExistingCtmService() {
        AlumniCtmSmsSender.smsEnabledOverride = true;
        Test.setMock(HttpCalloutMock.class, new CtmMock());
        Alumni__c a = makeAlumnus('(303) 555-0206', null, false, 'Text');
        Test.startTest();
        new AlumniCtmSmsSender().send(a, 'SMS', 'https://example.test/connect/start#t=abc');
        Test.stopTest();
        Assert.areEqual(1, ctmCalls, 'one mocked CTM call, no real callout');
    }

    private static Integer ctmCalls = 0;

    private class CtmMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest r) {
            ctmCalls++;
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"id":"m1","status":"sent"}');
            return res;
        }
    }

    @IsTest
    static void sendInvite_linkUsesFragmentAndNeverStoresRawToken() {
        RecordingSender s = useSenders();
        Alumni__c a = makeAlumnus('(303) 555-0207', 'a7@example.com', false, 'Email');

        AlumniInviteInvocable.sendInvite(new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Email') });

        String url = s.urls[0];
        Assert.isTrue(url.startsWith('https://example.test/connect/start#t='), url);
        String raw = url.substringAfter('#t=');
        Assert.areEqual(43, raw.length());
        Assert.isFalse(url.contains('?'), 'token only in the fragment');
        Alumni_Invite__c inv = [SELECT Token_Hash__c FROM Alumni_Invite__c WHERE Alumni__c = :a.Id];
        Assert.areEqual(AlumniTokenService.hash(raw), inv.Token_Hash__c);
        for (App_Audit_Event__c e : [SELECT Metadata_JSON__c FROM App_Audit_Event__c WITH SYSTEM_MODE]) {
            Assert.isFalse(e.Metadata_JSON__c.contains(raw), 'raw token never audited');
        }
    }

    @IsTest
    static void sendInvite_manualReturnsLinkOnceAndSendsNothing() {
        RecordingSender s = useSenders();
        Alumni__c a = makeAlumnus(null, null, false, null);

        List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Manual') });

        Assert.isTrue(out[0].success, out[0].message);
        Assert.isTrue(out[0].manualLink.startsWith('https://example.test/connect/start#t='));
        Assert.areEqual(0, s.urls.size());
        Assert.areEqual('Invited', [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c);
    }

    @IsTest
    static void sendInvite_activeAlumnusStatusIsNotDowngraded() {
        useSenders();
        Alumni__c a = makeAlumnus('(303) 555-0209', 'a9@example.com', false, 'Email');
        a.App_Status__c = 'Active';
        update a;
        AlumniInviteInvocable.sendInvite(new List<AlumniInviteInvocable.Request>{ req(a.Id, 'Email') });
        Assert.areEqual('Active', [SELECT App_Status__c FROM Alumni__c WHERE Id = :a.Id].App_Status__c);
    }

    @IsTest
    static void sendInvite_batchOverCapReturnsMessage() {
        useSenders();
        List<AlumniInviteInvocable.Request> reqs = new List<AlumniInviteInvocable.Request>();
        for (Integer i = 0; i < AlumniInviteInvocable.MAX_BATCH + 1; i++) {
            reqs.add(req(null, null));
        }
        List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(reqs);
        Assert.areEqual(reqs.size(), out.size());
        for (AlumniInviteInvocable.Result r : out) {
            Assert.isFalse(r.success);
            Assert.isTrue(r.message.contains('at most ' + AlumniInviteInvocable.MAX_BATCH), r.message);
        }
    }

    @IsTest
    static void sendInvite_batchWithinCapSucceedsForEach() {
        useSenders();
        List<AlumniInviteInvocable.Request> reqs = new List<AlumniInviteInvocable.Request>();
        for (Integer i = 0; i < AlumniInviteInvocable.MAX_BATCH; i++) {
            Alumni__c a = makeAlumnus('(303) 555-03' + String.valueOf(10 + i), 'b' + i + '@example.com', false, 'Email');
            reqs.add(req(a.Id, null));
        }
        Test.startTest();
        List<AlumniInviteInvocable.Result> out = AlumniInviteInvocable.sendInvite(reqs);
        Test.stopTest();
        for (AlumniInviteInvocable.Result r : out) {
            Assert.isTrue(r.success, r.message);
        }
    }

    @IsTest
    static void emailSender_usesNeutralSubjectAndBodyAndRequiresAddress() {
        Alumni__c a = makeAlumnus('(303) 555-0211', 'e1@example.com', false, 'Email');
        Test.startTest();
        try {
            new AlumniEmailSender().send(a, 'Email', 'https://example.test/connect/start#t=abc');
        } catch (AlumniAppException e) {
            // Sandboxes with system-only email deliverability reject non-staff recipients.
            Assert.areEqual('SEND_FAILED', e.getMessage());
        }
        Integer sent = Limits.getEmailInvocations();
        Test.stopTest();
        Assert.areEqual(1, sent);
        Assert.areEqual('Your Intrepid Connect link', AlumniEmailSender.SUBJECT);
        Assert.areEqual('Your Intrepid Connect link: https://x/start#t=abc', AlumniEmailSender.body('https://x/start#t=abc'));
        String code;
        try {
            new AlumniEmailSender().send(new Alumni__c(), 'Email', 'u');
        } catch (AlumniAppException e) {
            code = e.getMessage();
        }
        Assert.areEqual('NO_CONTACT_METHOD', code);
    }

    @IsTest
    static void staffPermissionSetCannotCreateInvitesDirectly() {
        // Permission set records are queryable; ObjectPermissions is the stored form of the metadata flag.
        List<ObjectPermissions> perms = [
            SELECT PermissionsCreate FROM ObjectPermissions
            WHERE Parent.Name = 'Alumni_App_Staff' AND SobjectType = 'Alumni_Invite__c'
        ];
        Assert.areEqual(1, perms.size());
        Assert.isFalse(perms[0].PermissionsCreate, 'staff create invites only through the invocable');
    }
}
