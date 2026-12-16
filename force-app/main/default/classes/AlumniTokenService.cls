/**
 * Personal-link invites for the alumni app.
 *
 * Runs WITHOUT SHARING on purpose: redeem() is reached by the Experience Cloud guest user,
 * who has no object access. All SOQL/DML is explicit SYSTEM_MODE because at API 68 plain DML
 * enforces field-level security and the guest user has none on these objects. Every query is scoped to the alumni Id passed in by staff code
 * (createInvite) or to the invite resolved from the token hash (redeem). Raw tokens are
 * returned once and never stored or logged; only the SHA-256 hex hash is persisted.
 */
public without sharing class AlumniTokenService {
  public static final Integer LINK_HOURS = 72;
  public static final String LINK_INVALID = 'LINK_INVALID';
  /** Real tokens are 43 chars; anything longer than this is rejected before hashing. */
  public static final Integer MAX_TOKEN_LENGTH = 200;

  /** True when the value cannot be a token we issued (blank or oversized). */
  public static Boolean isMalformed(String raw) {
    return String.isBlank(raw) || raw.trim().length() > MAX_TOKEN_LENGTH;
  }

  private static final Set<String> CHANNELS = new Set<String>{
    'SMS',
    'Email',
    'Manual'
  };

  /** 256-bit random token, base64url without padding (43 chars). */
  public static String newRawToken() {
    return EncodingUtil.base64Encode(Crypto.generateAesKey(256))
      .replace('+', '-')
      .replace('/', '_')
      .replace('=', '');
  }

  /** SHA-256 hex (64 chars) of the raw token. */
  public static String hash(String raw) {
    return EncodingUtil.convertToHex(
      Crypto.generateDigest('SHA-256', Blob.valueOf(raw))
    );
  }

  /**
   * Creates a Pending invite and returns the raw token once. Earlier Pending invites for the
   * same alumnus are revoked so only the newest link works. A blank channel is resolved from
   * Preferred_Contact_Method__c. Throws AlumniAppException OPTED_OUT, NO_CONTACT_METHOD,
   * DUPLICATE_CONTACT, INVALID_CHANNEL, ACCESS_REVOKED (App_Status__c = Revoked) or ALUMNI_NOT_FOUND.
   */
  public static String createInvite(Id alumniId, String channel) {
    List<Alumni__c> rows = [
      SELECT
        Id,
        Phone_Number__c,
        Alumni_Email__c,
        SMS_Opt_Out__c,
        Preferred_Contact_Method__c
      FROM Alumni__c
      WHERE Id = :alumniId
      WITH SYSTEM_MODE
      LIMIT 1
    ];
    if (rows.isEmpty()) {
      throw new AlumniAppException('ALUMNI_NOT_FOUND');
    }
    Alumni__c a = rows[0];
    if (AlumniSessionService.isAccessRevoked(a.Id)) {
      // Staff revoked app access; a new link needs App_Status__c cleared by hand first.
      refuse(a.Id, 'ACCESS_REVOKED', 'status=Revoked');
    }
    // An explicit channel chosen by staff wins over Preferred_Contact_Method__c; the
    // preference is only used when no channel is given. SMS is still refused when
    // SMS_Opt_Out__c is set, whatever the channel source.
    String ch = resolveChannel(a, channel);

    // 'Manual' is intentional: staff hand the link over in person (or as a QR code) to
    // alumni with no usable phone or email, so nothing is sent and the opt-out,
    // no-contact and duplicate-contact checks do not apply. The alumnus must still exist.
    if (ch == 'SMS') {
      if (a.SMS_Opt_Out__c) {
        refuse(a.Id, 'OPTED_OUT', 'channel=SMS');
      }
      if (String.isBlank(a.Phone_Number__c)) {
        refuse(a.Id, 'NO_CONTACT_METHOD', 'channel=SMS');
      }
      List<Id> others = othersWithPhone(a.Id, a.Phone_Number__c);
      if (!others.isEmpty()) {
        refuse(
          a.Id,
          'DUPLICATE_CONTACT',
          'channel=SMS; sharedWith=' + String.join(others, ',')
        );
      }
    } else if (ch == 'Email') {
      if (String.isBlank(a.Alumni_Email__c)) {
        refuse(a.Id, 'NO_CONTACT_METHOD', 'channel=Email');
      }
      List<Id> others = new List<Id>();
      for (Alumni__c o : [
        SELECT Id
        FROM Alumni__c
        WHERE Alumni_Email__c = :a.Alumni_Email__c AND Id != :a.Id
        WITH SYSTEM_MODE
        LIMIT 20
      ]) {
        others.add(o.Id);
      }
      if (!others.isEmpty()) {
        refuse(
          a.Id,
          'DUPLICATE_CONTACT',
          'channel=Email; sharedWith=' + String.join(others, ',')
        );
      }
    }

    List<Alumni_Invite__c> pending = [
      SELECT Id
      FROM Alumni_Invite__c
      WHERE Alumni__c = :a.Id AND Status__c = 'Pending'
      WITH SYSTEM_MODE
    ];
    for (Alumni_Invite__c p : pending) {
      p.Status__c = 'Revoked';
    }
    Database.update(pending, AccessLevel.SYSTEM_MODE);

    String raw = newRawToken();
    Database.insert(
      new Alumni_Invite__c(
        Alumni__c = a.Id,
        Channel__c = ch,
        Status__c = 'Pending',
        Token_Hash__c = hash(raw),
        Expires_At__c = System.now().addHours(LINK_HOURS),
        Failed_Attempts__c = 0
      ),
      AccessLevel.SYSTEM_MODE
    );
    AlumniAuditService.log(
      a.Id,
      'INVITE_CREATED',
      'channel=' + ch + '; revokedPrior=' + pending.size()
    );
    return raw;
  }

  /**
   * Redeems a link. Returns the alumni Id and marks the invite Redeemed. Unknown, malformed,
   * expired, used or revoked tokens, and links for an alumnus whose App_Status__c is Revoked, all throw AlumniAppException('LINK_INVALID') so callers
   * cannot tell whether a record exists. Failure audits are written before the throw; the
   * calling controller must catch the exception (not rethrow) for them to commit.
   */
  public static Id redeem(String rawToken) {
    if (isMalformed(rawToken)) {
      AlumniAuditService.log(null, 'REDEEM_FAILED', 'reason=malformed');
      throw new AlumniAppException(LINK_INVALID);
    }
    List<Alumni_Invite__c> rows = [
      SELECT Id, Alumni__c, Status__c, Expires_At__c
      FROM Alumni_Invite__c
      WHERE Token_Hash__c = :hash(rawToken.trim())
      WITH SYSTEM_MODE
      LIMIT 1
      FOR UPDATE
    ];
    if (rows.isEmpty()) {
      AlumniAuditService.log(null, 'REDEEM_FAILED', 'reason=unknown');
      throw new AlumniAppException(LINK_INVALID);
    }
    Alumni_Invite__c inv = rows[0];
    if (inv.Status__c != 'Pending') {
      AlumniAuditService.log(
        inv.Alumni__c,
        'REDEEM_FAILED',
        'reason=' + inv.Status__c + '; invite=' + inv.Id
      );
      throw new AlumniAppException(LINK_INVALID);
    }
    if (inv.Expires_At__c == null || inv.Expires_At__c <= System.now()) {
      inv.Status__c = 'Expired';
      Database.update(inv, AccessLevel.SYSTEM_MODE);
      AlumniAuditService.log(
        inv.Alumni__c,
        'REDEEM_FAILED',
        'reason=expired; invite=' + inv.Id
      );
      throw new AlumniAppException(LINK_INVALID);
    }
    if (AlumniSessionService.isAccessRevoked(inv.Alumni__c)) {
      inv.Status__c = 'Revoked';
      Database.update(inv, AccessLevel.SYSTEM_MODE);
      AlumniAuditService.log(
        inv.Alumni__c,
        'REDEEM_FAILED',
        'reason=accessRevoked; invite=' + inv.Id
      );
      throw new AlumniAppException(LINK_INVALID);
    }
    inv.Status__c = 'Redeemed';
    inv.Redeemed_At__c = System.now();
    Database.update(inv, AccessLevel.SYSTEM_MODE);
    AlumniAuditService.log(inv.Alumni__c, 'LINK_REDEEMED', 'invite=' + inv.Id);
    return inv.Alumni__c;
  }

  /** Resolves the channel exactly as createInvite will (explicit channel, else preference). Audits and throws like createInvite on refusal. */
  public static String resolveChannel(Alumni__c a, String channel) {
    if (String.isNotBlank(channel)) {
      for (String c : CHANNELS) {
        if (c.equalsIgnoreCase(channel.trim())) {
          return c;
        }
      }
      throw new AlumniAppException('INVALID_CHANNEL');
    }
    if (
      a.Preferred_Contact_Method__c == 'Email' &&
      String.isNotBlank(a.Alumni_Email__c)
    ) {
      return 'Email';
    }
    if (String.isNotBlank(a.Phone_Number__c) && !a.SMS_Opt_Out__c) {
      return 'SMS';
    }
    if (String.isNotBlank(a.Alumni_Email__c)) {
      return 'Email';
    }
    if (a.SMS_Opt_Out__c && String.isNotBlank(a.Phone_Number__c)) {
      refuse(a.Id, 'OPTED_OUT', 'channel=auto');
    }
    refuse(a.Id, 'NO_CONTACT_METHOD', 'channel=auto');
    return null;
  }

  /** Other alumni whose main or alternate phone has the same last 10 digits. */
  private static List<Id> othersWithPhone(Id selfId, String phone) {
    String digits = lastTen(phone);
    List<Id> out = new List<Id>();
    if (digits.length() < 7) {
      return out;
    }
    String pattern = '%' + digits.right(4) + '%';
    for (Alumni__c o : [
      SELECT Id, Phone_Number__c, Patient_Alt_Phone_Number__c
      FROM Alumni__c
      WHERE
        Id != :selfId
        AND (Phone_Number__c LIKE :pattern
        OR Patient_Alt_Phone_Number__c LIKE :pattern)
      WITH SYSTEM_MODE
      LIMIT 500
    ]) {
      if (
        lastTen(o.Phone_Number__c) == digits ||
        lastTen(o.Patient_Alt_Phone_Number__c) == digits
      ) {
        out.add(o.Id);
      }
    }
    return out;
  }

  private static String lastTen(String phone) {
    String d = phone == null ? '' : phone.replaceAll('[^0-9]', '');
    return d.right(10);
  }

  /** Audits the refusal (flag for staff) and throws. */
  private static void refuse(Id alumniId, String code, String detail) {
    AlumniAuditService.log(alumniId, 'INVITE_REFUSED_' + code, detail);
    throw new AlumniAppException(code);
  }
}
