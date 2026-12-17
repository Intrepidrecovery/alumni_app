// Sample published resources for the Intrepid Connect Resources page. SANDBOX ONLY.
// Not metadata and not in manifest/package-app.xml. Generic, public, national resources only.
// Run:  sf apex run --target-org sbx --file scripts/apex/seedAlumniResources.apex
// Safe to re-run: a resource whose Title__c already exists is skipped.
// Remove: delete the Alumni_Resource__c records with these titles (list view "Published").
if (![SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox) {
  throw new IllegalArgumentException('Sandbox only: refusing to seed a production org.');
}
List<Alumni_Resource__c> wanted = new List<Alumni_Resource__c>{
  new Alumni_Resource__c(
    Title__c = '988 Suicide & Crisis Lifeline',
    Description__c = 'Call or text 988, or chat online, any time, day or night. Free and confidential.',
    Category__c = 'Urgent help',
    Url__c = 'https://988lifeline.org',
    Phone__c = '988',
    Sort_Order__c = 1,
    Published__c = true
  ),
  new Alumni_Resource__c(
    Title__c = 'SAMHSA National Helpline',
    Description__c = 'Free, confidential treatment referral and information, 24/7, in English and Spanish.',
    Category__c = 'Urgent help',
    Url__c = 'https://www.samhsa.gov/find-help/helplines/national-helpline',
    Phone__c = '1-800-662-4357',
    Sort_Order__c = 2,
    Published__c = true
  ),
  new Alumni_Resource__c(
    Title__c = 'Find an AA meeting',
    Description__c = 'Search in-person and online Alcoholics Anonymous meetings.',
    Category__c = 'Community and meetings',
    Url__c = 'https://www.aa.org/find-aa',
    Sort_Order__c = 1,
    Published__c = true
  ),
  new Alumni_Resource__c(
    Title__c = 'SMART Recovery meetings',
    Description__c = 'Free in-person and online mutual-support meetings.',
    Category__c = 'Community and meetings',
    Url__c = 'https://smartrecovery.org',
    Sort_Order__c = 2,
    Published__c = true
  ),
  new Alumni_Resource__c(
    Title__c = '211',
    Description__c = 'Local help with housing, food, utilities and other everyday needs.',
    Category__c = 'Daily life',
    Url__c = 'https://www.211.org',
    Phone__c = '211',
    Sort_Order__c = 1,
    Published__c = true
  ),
  new Alumni_Resource__c(
    Title__c = 'FindTreatment.gov',
    Description__c = 'Find licensed treatment facilities near you.',
    Category__c = 'Daily life',
    Url__c = 'https://findtreatment.gov',
    Sort_Order__c = 2,
    Published__c = true
  )
};
Set<String> existing = new Set<String>();
for (Alumni_Resource__c r : [SELECT Title__c FROM Alumni_Resource__c]) {
  existing.add(r.Title__c);
}
List<Alumni_Resource__c> toInsert = new List<Alumni_Resource__c>();
for (Alumni_Resource__c r : wanted) {
  if (!existing.contains(r.Title__c)) {
    toInsert.add(r);
  }
}
insert toInsert;
System.debug(LoggingLevel.WARN, 'SEED inserted=' + toInsert.size() + ' skipped=' + (wanted.size() - toInsert.size()));
