@IsTest
private class AlumniAuditServiceTest {

    @IsTest
    static void log_writesAuditEventWithAlumniIdInMetadata() {
        Alumni__c a = new Alumni__c();
        insert a;
        Test.startTest();
        AlumniAuditService.log(a.Id, 'CHECKIN_SUBMITTED', 'mood=Good');
        Test.stopTest();

        App_Audit_Event__c e = [
            SELECT Name, Event_Type__c, Summary__c, Event_Id__c, Occurred_At__c, Actor_Name__c, Metadata_JSON__c
            FROM App_Audit_Event__c WITH SYSTEM_MODE
        ];
        Assert.areEqual('ALUMNI_APP_CHECKIN_SUBMITTED', e.Event_Type__c);
        Assert.areEqual('Alumni app', e.Actor_Name__c);
        Assert.isNotNull(e.Occurred_At__c);
        Assert.areEqual(36, e.Event_Id__c.length(), 'UUID');
        Assert.isTrue(String.isNotBlank(e.Name));
        Assert.isTrue(String.isNotBlank(e.Summary__c));
        Map<String, Object> meta = (Map<String, Object>) JSON.deserializeUntyped(e.Metadata_JSON__c);
        Assert.areEqual(String.valueOf(a.Id), meta.get('alumniId'));
        Assert.areEqual('mood=Good', meta.get('detail'));
    }

    @IsTest
    static void log_acceptsNullAlumniAndDetail() {
        AlumniAuditService.log(null, 'REDEEM_FAILED', null);
        App_Audit_Event__c e = [SELECT Event_Type__c, Metadata_JSON__c FROM App_Audit_Event__c WITH SYSTEM_MODE];
        Assert.areEqual('ALUMNI_APP_REDEEM_FAILED', e.Event_Type__c);
        Map<String, Object> meta = (Map<String, Object>) JSON.deserializeUntyped(e.Metadata_JSON__c);
        Assert.isNull(meta.get('alumniId'));
    }
}
