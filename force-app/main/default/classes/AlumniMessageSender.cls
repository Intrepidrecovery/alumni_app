/** Delivers a personal link to one alumnus. Implementations throw AlumniAppException on failure. */
public interface AlumniMessageSender {
    /** channel is 'SMS' or 'Email'. url contains the raw token and must never be logged or stored. */
    void send(Alumni__c alumnus, String channel, String url);
}
