/**
 * Thrown by the alumni app services. The message is always a short machine code
 * (LINK_INVALID, SESSION_INVALID, IDENTITY_REQUIRED, OPTED_OUT, NO_CONTACT_METHOD,
 * DUPLICATE_CONTACT, INVALID_CHANNEL, ALUMNI_NOT_FOUND) and never carries PHI or tokens.
 */
public class AlumniAppException extends Exception {}
