/**
 * Staff action "Revoke app access": launched from the Revoke_Alumni_App_Access flow (quick action
 * Alumni__c.Revoke_App_Access). Revokes every app session and Pending invite of the alumnus, sets
 * App_Status__c = Revoked and writes an APP_ACCESS_REVOKED audit (AlumniSessionService.revokeAccess).
 *
 * While App_Status__c is Revoked the app refuses that alumnus everywhere (session validation,
 * identity check, link redeem) and Send App Link refuses to create a link. Re-inviting is a
 * deliberate staff decision: change App Status from Revoked by hand, then send a new link.
 *
 * Without sharing because staff cannot edit sessions' or invites' status directly; the running
 * user must still be able to read the Alumni__c record (sharing and object access enforced with
 * a USER_MODE query, as in AlumniInviteInvocable). All DML is explicit SYSTEM_MODE.
 * Not callable by the site guest (not @AuraEnabled; guest has no class access).
 */
public without sharing class AlumniRevokeAccessInvocable {
  public static final Integer MAX_BATCH = 50;

  public class Request {
    @InvocableVariable(label='Alumni Id' required=true)
    public Id alumniId;
  }

  public class Result {
    @InvocableVariable
    public Id alumniId;
    @InvocableVariable
    public Boolean success;
    @InvocableVariable
    public String message;
  }

  @InvocableMethod(
    label='Revoke Alumni App Access'
    description='Signs the alumnus out of the app everywhere, cancels unused links and sets App Status to Revoked.'
  )
  public static List<Result> revokeAccess(List<Request> requests) {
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
        out.add(
          result(
            r.alumniId,
            false,
            'Revoke at most ' + MAX_BATCH + ' alumni at a time.'
          )
        );
      }
      return out;
    }
    Set<Id> visible = visibleToRunningUser(ids);
    Map<Id, Result> done = new Map<Id, Result>();
    for (Request r : requests) {
      if (r.alumniId != null && done.containsKey(r.alumniId)) {
        out.add(done.get(r.alumniId));
        continue;
      }
      Result res;
      if (r.alumniId == null || !visible.contains(r.alumniId)) {
        res = result(r.alumniId, false, 'That record could not be found.');
      } else {
        Savepoint sp = Database.setSavepoint();
        try {
          AlumniSessionService.revokeAccess(r.alumniId);
          res = result(
            r.alumniId,
            true,
            'App access revoked. This person is signed out and unused links no longer work. To invite them again, first change App Status from Revoked.'
          );
        } catch (Exception e) {
          Database.rollback(sp);
          res = result(
            r.alumniId,
            false,
            'App access could not be revoked. Try again.'
          );
        }
      }
      if (r.alumniId != null) {
        done.put(r.alumniId, res);
      }
      out.add(res);
    }
    return out;
  }

  private static Set<Id> visibleToRunningUser(Set<Id> ids) {
    Set<Id> ok = new Set<Id>();
    if (ids.isEmpty()) {
      return ok;
    }
    try {
      for (Alumni__c a : [
        SELECT Id
        FROM Alumni__c
        WHERE Id IN :ids
        WITH USER_MODE
      ]) {
        ok.add(a.Id);
      }
    } catch (QueryException e) {
      // No read access to the object at all: nothing is visible.
    }
    return ok;
  }

  private static Result result(Id alumniId, Boolean success, String message) {
    Result r = new Result();
    r.alumniId = alumniId;
    r.success = success;
    r.message = message;
    return r;
  }
}
