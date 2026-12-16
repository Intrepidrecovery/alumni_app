/**
 * Writes App_Audit_Event__c rows for the alumni app.
 * App_Audit_Event__c has no Alumni__c lookup, so the alumni Id and detail go in Metadata_JSON__c.
 * DML is explicit SYSTEM_MODE: at API 68 plain DML enforces field-level security, and the
 * guest user (and most staff) have no FLS on App_Audit_Event__c.
 * Callers must never pass raw tokens, dates of birth or other PHI in action or detail.
 */
public with sharing class AlumniAuditService {

    public static final String PREFIX = 'ALUMNI_APP_';
    public static final String ACTOR = 'Alumni app';

    public static void log(Id alumniId, String action, String detail) {
        String type = PREFIX + (String.isBlank(action) ? 'UNKNOWN' : action.trim().toUpperCase());
        Map<String, Object> meta = new Map<String, Object>{
            'alumniId' => alumniId == null ? null : String.valueOf(alumniId),
            'action' => action,
            'detail' => detail
        };
        Database.insert(new App_Audit_Event__c(
            Name = type.left(80),
            Event_Type__c = type.left(255),
            Event_Id__c = UUID.randomUUID().toString(),
            Occurred_At__c = System.now(),
            Actor_Name__c = ACTOR,
            Summary__c = ACTOR + ': ' + type.removeStart(PREFIX).replace('_', ' ').toLowerCase(),
            Metadata_JSON__c = JSON.serialize(meta)
        ), AccessLevel.SYSTEM_MODE);
    }
}
