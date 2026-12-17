/**
 * Guest security for the Intrepid Connect site (Task 7).
 *
 * Runs against the REAL guest user of the "Intrepid Connect" Experience Cloud
 * site (Site.Name = 'Intrepid_Connect1'), so the org must contain that site.
 * The guest profile may run AlumniAppController and nothing else: no object
 * access, no field access, no other Apex class, no login/registration pages.
 * AlumniAppController exposes exactly eleven @AuraEnabled methods (GUEST_METHODS);
 * events, resources and check-ins are read only through it, never directly.
 */
@IsTest
private class GuestAccessTest {
  private static final String SITE_NAME = 'Intrepid_Connect1';
  private static final String GUEST_CLASS = 'AlumniAppController';
  private static final List<String> APP_OBJECTS = new List<String>{
    'Alumni__c',
    'Alumni_Check_In__c',
    'Alumni_Invite__c',
    'Alumni_App_Session__c',
    'App_Audit_Event__c',
    'Alumni_Event__c',
    'Alumni_Resource__c'
  };
  /** The whole guest-callable surface. Adding a method means updating this list on purpose. */
  private static final Set<String> GUEST_METHODS = new Set<String>{
    'redeemLink',
    'confirmIdentity',
    'completeFirstRun',
    'updateSobrietyDate',
    'getHome',
    'submitCheckIn',
    'getRecovery',
    'getEvents',
    'getResources',
    'getSupport',
    'requestCallback'
  };
  // Visualforce error pages the companion VF site needs; nothing else.
  private static final Set<String> ALLOWED_PAGES = new Set<String>{
    'BandwidthExceeded',
    'Exception',
    'FileNotFound',
    'InMaintenance',
    'UnderConstruction'
  };

  private static User guestUser() {
    List<Site> sites = [
      SELECT GuestUserId
      FROM Site
      WHERE Name = :SITE_NAME
      LIMIT 1
    ];
    Assert.isFalse(
      sites.isEmpty() || sites[0].GuestUserId == null,
      'Expected the Intrepid Connect site (' + SITE_NAME + ') with a guest user'
    );
    return [
      SELECT Id, ProfileId, UserType, IsActive
      FROM User
      WHERE Id = :sites[0].GuestUserId
    ];
  }

  /** Permission sets that grant the guest anything: its profile's own set plus assignments. */
  private static Set<Id> guestPermissionSetIds(User guest) {
    Set<Id> ids = new Set<Id>();
    for (PermissionSetAssignment psa : [
      SELECT PermissionSetId
      FROM PermissionSetAssignment
      WHERE AssigneeId = :guest.Id
    ]) {
      ids.add(psa.PermissionSetId);
    }
    for (PermissionSet ps : [
      SELECT Id
      FROM PermissionSet
      WHERE ProfileId = :guest.ProfileId
    ]) {
      ids.add(ps.Id);
    }
    return ids;
  }

  private static Alumni__c makeAlumnus() {
    Alumni__c a = new Alumni__c(
      Alumni_First_Name__c = 'Guesttest',
      Patient_DOB__c = Date.newInstance(1990, 4, 12)
    );
    insert a;
    return a;
  }

  /** True when the guest cannot read the object in user mode. */
  private static Boolean queryDenied(String soql, Id recordId) {
    try {
      List<SObject> rows = Database.queryWithBinds(
        soql,
        new Map<String, Object>{ 'recordId' => recordId },
        AccessLevel.USER_MODE
      );
      return rows.isEmpty();
    } catch (QueryException e) {
      return true;
    }
  }

  @IsTest
  static void guestUser_isTheRealIntrepidConnectSiteGuest() {
    User guest = guestUser();
    Assert.areEqual('Guest', guest.UserType);
    Assert.isTrue(guest.IsActive);
    Assert.areEqual(
      'Intrepid Connect Profile',
      [SELECT Name FROM Profile WHERE Id = :guest.ProfileId].Name
    );
  }

  @IsTest
  static void guestUser_cannotQueryAlumniObject() {
    User guest = guestUser();
    Alumni__c a = makeAlumnus();

    Boolean describeReadable;
    Boolean dobReadable;
    Boolean listDenied;
    Boolean byIdDenied;
    System.runAs(guest) {
      describeReadable = Schema.SObjectType.Alumni__c.isAccessible();
      dobReadable = Schema.SObjectType.Alumni__c.fields.Patient_DOB__c.isAccessible();
      listDenied = queryDenied(
        'SELECT Id, Patient_DOB__c FROM Alumni__c',
        null
      );
      byIdDenied = queryDenied(
        'SELECT Id, Patient_DOB__c FROM Alumni__c WHERE Id = :recordId',
        a.Id
      );
    }
    Assert.isFalse(describeReadable, 'guest must not read Alumni__c');
    Assert.isFalse(dobReadable, 'guest must not read Patient_DOB__c');
    Assert.isTrue(listDenied, 'guest query of Alumni__c must be denied');
    Assert.isTrue(
      byIdDenied,
      'guest query of a known alumni id must be denied'
    );
  }

  @IsTest
  static void guestUser_cannotQueryCheckInsOrInvites() {
    User guest = guestUser();
    Alumni__c a = makeAlumnus();
    String link = AlumniTokenService.createInvite(a.Id, 'Manual');
    AlumniAppController.SessionResult s = AlumniAppController.redeemLink(link);
    Assert.isTrue(s.ok);
    Assert.isTrue(
      AlumniAppController.confirmIdentity(s.sessionToken, a.Patient_DOB__c).ok
    );
    Assert.isTrue(
      AlumniAppController.submitCheckIn(
          s.sessionToken,
          'Good',
          'None',
          null,
          false
        )
        .ok
    );
    Id checkInId = [SELECT Id FROM Alumni_Check_In__c LIMIT 1].Id;
    Alumni_Event__c ev = new Alumni_Event__c(
      Title__c = 'Guesttest event',
      Start__c = System.now().addDays(1),
      Published__c = true
    );
    insert ev;
    Id eventId = ev.Id;
    insert new Alumni_Resource__c(
      Title__c = 'Guesttest resource',
      Published__c = true
    );

    Map<String, Boolean> denied = new Map<String, Boolean>();
    Map<String, Boolean> readable = new Map<String, Boolean>();
    System.runAs(guest) {
      denied.put(
        'Alumni_Check_In__c',
        queryDenied('SELECT Id, Mood__c FROM Alumni_Check_In__c', null)
      );
      denied.put(
        'Alumni_Check_In__c by id',
        queryDenied(
          'SELECT Id FROM Alumni_Check_In__c WHERE Id = :recordId',
          checkInId
        )
      );
      denied.put(
        'Alumni_Invite__c',
        queryDenied('SELECT Id, Token_Hash__c FROM Alumni_Invite__c', null)
      );
      denied.put(
        'Alumni_App_Session__c',
        queryDenied('SELECT Id FROM Alumni_App_Session__c', null)
      );
      denied.put(
        'App_Audit_Event__c',
        queryDenied('SELECT Id FROM App_Audit_Event__c', null)
      );
      denied.put(
        'Alumni_Event__c',
        queryDenied('SELECT Id, Title__c FROM Alumni_Event__c', null)
      );
      denied.put(
        'Alumni_Event__c by id',
        queryDenied(
          'SELECT Id FROM Alumni_Event__c WHERE Id = :recordId',
          eventId
        )
      );
      denied.put(
        'Alumni_Resource__c',
        queryDenied('SELECT Id, Title__c FROM Alumni_Resource__c', null)
      );
      for (String objectName : APP_OBJECTS) {
        readable.put(
          objectName,
          Schema.getGlobalDescribe()
            .get(objectName)
            .getDescribe()
            .isAccessible()
        );
      }
    }
    for (String key : denied.keySet()) {
      Assert.isTrue(denied.get(key), 'guest query must be denied: ' + key);
    }
    for (String objectName : readable.keySet()) {
      Assert.isFalse(
        readable.get(objectName),
        'guest must not read ' + objectName
      );
    }
  }

  @IsTest
  static void guestProfile_hasNoObjectOrFieldPermissions() {
    Set<Id> permSetIds = guestPermissionSetIds(guestUser());
    // Only rows that grant something count (a metadata deploy can leave rows with every flag false).
    List<ObjectPermissions> objectPerms = [
      SELECT SobjectType
      FROM ObjectPermissions
      WHERE
        ParentId IN :permSetIds
        AND (PermissionsRead = TRUE
        OR PermissionsCreate = TRUE
        OR PermissionsEdit = TRUE
        OR PermissionsDelete = TRUE
        OR PermissionsViewAllRecords = TRUE
        OR PermissionsModifyAllRecords = TRUE)
    ];
    List<FieldPermissions> appFieldPerms = [
      SELECT Field
      FROM FieldPermissions
      WHERE
        ParentId IN :permSetIds
        AND SobjectType IN :APP_OBJECTS
        AND (PermissionsRead = TRUE
        OR PermissionsEdit = TRUE)
    ];
    List<FieldPermissions> fieldPerms = [
      SELECT Field
      FROM FieldPermissions
      WHERE
        ParentId IN :permSetIds
        AND (PermissionsRead = TRUE
        OR PermissionsEdit = TRUE)
      LIMIT 20
    ];
    Assert.areEqual(
      0,
      appFieldPerms.size(),
      'guest must have no field access on alumni app objects: ' + appFieldPerms
    );
    Assert.areEqual(
      0,
      objectPerms.size(),
      'guest must have no object access: ' + objectPerms
    );
    Assert.areEqual(
      0,
      fieldPerms.size(),
      'guest must have no field access at all: ' + fieldPerms
    );
  }

  @IsTest
  static void guestUser_canCallOnlyAlumniAppController() {
    Set<Id> permSetIds = guestPermissionSetIds(guestUser());
    Set<Id> classIds = new Set<Id>();
    for (SetupEntityAccess sea : [
      SELECT SetupEntityId
      FROM SetupEntityAccess
      WHERE ParentId IN :permSetIds AND SetupEntityType = 'ApexClass'
    ]) {
      classIds.add(sea.SetupEntityId);
    }
    Set<String> classNames = new Set<String>();
    for (ApexClass c : [SELECT Name FROM ApexClass WHERE Id IN :classIds]) {
      classNames.add(c.Name);
    }
    Assert.areEqual(
      new Set<String>{ GUEST_CLASS },
      classNames,
      'guest Apex class access must be exactly AlumniAppController'
    );
  }

  /** Names of @AuraEnabled methods declared in Apex source (comments removed first). */
  @TestVisible
  private static Set<String> auraEnabledMethods(String source) {
    String code = '';
    Integer pos = 0;
    while (pos < source.length()) {
      Integer open = source.indexOf('/*', pos);
      if (open < 0) {
        code += source.substring(pos);
        break;
      }
      code += source.substring(pos, open);
      Integer close = source.indexOf('*/', open + 2);
      pos = close < 0 ? source.length() : close + 2;
    }
    List<String> lines = new List<String>();
    for (String line : code.split('\n')) {
      Integer slash = line.indexOf('//');
      lines.add(slash >= 0 && !line.contains('://') ? line.left(slash) : line);
    }
    code = String.join(lines, '\n');
    Set<String> names = new Set<String>();
    Matcher m = Pattern.compile(
        '(?i)@AuraEnabled(?:\\([^)]*\\))?\\s+([^;={}()]*)\\('
      )
      .matcher(code);
    while (m.find()) {
      List<String> words = m.group(1).trim().split('\\s+');
      names.add(words[words.size() - 1]);
    }
    return names;
  }

  @IsTest
  static void auraEnabledMethodParser_findsMethodsNotFields() {
    String sample =
      '/* @AuraEnabled public static X notReal(String a) */\n' +
      'public class Foo {\n' +
      '  public class R { @AuraEnabled\n public Boolean ok = false; @AuraEnabled public List<String> xs; }\n' +
      '  @AuraEnabled\n  public static R one(String a) { return null; }\n' +
      '  @AuraEnabled(cacheable=true)\n  public static List<R> two() { return null; }\n' +
      '  // @AuraEnabled public static R three()\n' +
      '}';
    Assert.areEqual(
      new Set<String>{ 'one', 'two' },
      auraEnabledMethods(sample)
    );
  }

  @IsTest
  static void alumniAppController_exposesExactlyTheElevenGuestMethods() {
    ApexClass c = [
      SELECT Body
      FROM ApexClass
      WHERE Name = :GUEST_CLASS AND NamespacePrefix = NULL
      LIMIT 1
    ];
    Set<String> found = auraEnabledMethods(c.Body);
    Assert.areEqual(11, GUEST_METHODS.size());
    Assert.areEqual(
      GUEST_METHODS,
      found,
      'AlumniAppController @AuraEnabled methods changed: ' + found
    );
  }

  @IsTest
  static void guestProfile_hasNoLoginOrRegistrationPages() {
    Set<Id> permSetIds = guestPermissionSetIds(guestUser());
    Set<Id> pageIds = new Set<Id>();
    for (SetupEntityAccess sea : [
      SELECT SetupEntityId
      FROM SetupEntityAccess
      WHERE ParentId IN :permSetIds AND SetupEntityType = 'ApexPage'
    ]) {
      pageIds.add(sea.SetupEntityId);
    }
    Set<String> extra = new Set<String>();
    for (ApexPage p : [SELECT Name FROM ApexPage WHERE Id IN :pageIds]) {
      if (!ALLOWED_PAGES.contains(p.Name)) {
        extra.add(p.Name);
      }
    }
    Assert.isTrue(
      extra.isEmpty(),
      'guest must only reach Visualforce error pages; also has: ' + extra
    );
  }

  // ---------- fix round 1: user permissions and setup-entity types ----------

  private static final List<String> FORBIDDEN_USER_PERMS = new List<String>{
    'PermissionsApiEnabled',
    'PermissionsViewAllData',
    'PermissionsModifyAllData',
    'PermissionsRunFlow',
    'PermissionsEditTask',
    'PermissionsViewSetup'
  };
  private static final Set<String> ALLOWED_ENTITY_TYPES = new Set<String>{
    'ApexClass',
    'ApexPage',
    'TabSet'
  };

  private static PermissionSet guestProfilePermissionSet(User guest) {
    return [
      SELECT
        Id,
        PermissionsApiEnabled,
        PermissionsViewAllData,
        PermissionsModifyAllData,
        PermissionsRunFlow,
        PermissionsEditTask,
        PermissionsViewSetup
      FROM PermissionSet
      WHERE ProfileId = :guest.ProfileId
      LIMIT 1
    ];
  }

  /** Names of forbidden user permissions that are switched on. */
  private static List<String> forbiddenPermsEnabled(PermissionSet ps) {
    List<String> enabledPerms = new List<String>();
    for (String perm : FORBIDDEN_USER_PERMS) {
      if (ps.get(perm) == true) {
        enabledPerms.add(perm);
      }
    }
    return enabledPerms;
  }

  /** Setup-entity types outside the allowed set. */
  private static Set<String> disallowedEntityTypes(Set<String> types) {
    Set<String> extra = new Set<String>(types);
    extra.removeAll(ALLOWED_ENTITY_TYPES);
    return extra;
  }

  @IsTest
  static void permissionChecks_catchWrongValues() {
    // Proves the checks below would fail on a bad profile, not just pass on a good one.
    PermissionSet bad = new PermissionSet(
      PermissionsApiEnabled = true,
      PermissionsRunFlow = true
    );
    Assert.areEqual(
      new List<String>{ 'PermissionsApiEnabled', 'PermissionsRunFlow' },
      forbiddenPermsEnabled(bad)
    );
    Assert.areEqual(
      new Set<String>{ 'Flow', 'CustomPermission' },
      disallowedEntityTypes(
        new Set<String>{ 'ApexClass', 'Flow', 'CustomPermission', 'TabSet' }
      )
    );
  }

  @IsTest
  static void guestProfile_hasNoPowerfulUserPermissions() {
    User guest = guestUser();
    List<String> enabledPerms = new List<String>();
    enabledPerms.addAll(
      forbiddenPermsEnabled(guestProfilePermissionSet(guest))
    );
    for (PermissionSetAssignment psa : [
      SELECT
        PermissionSet.PermissionsApiEnabled,
        PermissionSet.PermissionsViewAllData,
        PermissionSet.PermissionsModifyAllData,
        PermissionSet.PermissionsRunFlow,
        PermissionSet.PermissionsEditTask,
        PermissionSet.PermissionsViewSetup
      FROM PermissionSetAssignment
      WHERE AssigneeId = :guest.Id
    ]) {
      enabledPerms.addAll(forbiddenPermsEnabled(psa.PermissionSet));
    }
    Assert.isTrue(
      enabledPerms.isEmpty(),
      'guest must not have: ' + enabledPerms
    );
  }

  @IsTest
  static void guestProfile_grantsOnlyClassPageAndAppEntities() {
    Set<String> types = new Set<String>();
    for (SetupEntityAccess sea : [
      SELECT SetupEntityType
      FROM SetupEntityAccess
      WHERE ParentId IN :guestPermissionSetIds(guestUser())
    ]) {
      types.add(sea.SetupEntityType);
    }
    Set<String> extra = disallowedEntityTypes(types);
    Assert.isTrue(
      extra.isEmpty(),
      'guest must only have Apex class, page and app access; also has: ' + extra
    );
  }
}
