/****************************************************************
* Class Name   : MCubeCallActivityService
* Company      : Fingertipplus
* Created Date : 09-12-2026
* @author      : Srivalli
* Used By      : MCube Call Activity LWC (mcubeCallActivity)
*
* @description : Provides recent call details and paginated call
*                history for the logged-in Salesforce user.
*
*                Features:
*                1. Retrieves the currently active MCube call and,
*                   when there is none, the latest call of today.
*                2. Retrieves call history based on date filters.
*                3. Supports sorting and pagination.
*                4. Returns Lead information with call details.
*                5. Enforces sharing, CRUD and FLS through the
*                   sharing declaration and USER_MODE queries.
*
* Change Log   :
* 09-12-2026   : Fallback to latest call of today when no active
*                call exists (matches approved UI).
*                Fixed unresolved :pageSize bind in dynamic SOQL by
*                using Database.queryWithBinds with USER_MODE.
*                Added deterministic tie-break sort for pagination.
*                Added pageSize to the response for the LWC pager.
*                Added AuraHandledException error handling.
****************************************************************/
public with sharing class MCubeCallActivityService {

    private static final Integer PAGE_SIZE = 3;
    private static final Integer MAX_SOQL_OFFSET = 2000;

    private static final String FILTER_LAST_HOUR = 'Last 1 Hour';
    private static final String FILTER_YESTERDAY = 'Yesterday';

    private static final String DEFAULT_SORT_FIELD = 'Start_Time__c';
    private static final String SORT_ASC = 'ASC';
    private static final String SORT_DESC = 'DESC';

    /*
     * Whitelist of sortable fields. User input is never added
     * directly to the dynamic SOQL query.
     */
    private static final Map<String, String> SORT_FIELD_MAP =
        new Map<String, String>{
            'LeadName'   => 'Lead__r.Name',
            'CallType'   => 'Call_Type__c',
            'CallStatus' => 'Status__c',
            'DateTime'   => 'End_Time__c',
            'StartDate'  => 'Start_Time__c'
        };

    private static final String CALL_FIELDS =
        'Id, Call_Id__c, Call_Type__c, Status__c, ' +
        'Start_Time__c, End_Time__c, Lead__c, ' +
        'Lead__r.Name, Lead__r.MobilePhone, Lead__r.Status';

    /*
     * DTO used to return individual call information to LWC.
     */
    public class CallActivityDTO {
        @AuraEnabled public Id callRecordId { get; set; }
        @AuraEnabled public String mcubeCallId { get; set; }
        @AuraEnabled public Id leadId { get; set; }
        @AuraEnabled public String leadName { get; set; }
        @AuraEnabled public String leadMobile { get; set; }
        @AuraEnabled public String leadStatus { get; set; }
        @AuraEnabled public String callType { get; set; }
        @AuraEnabled public String callStatus { get; set; }
        @AuraEnabled public Datetime startTime { get; set; }
        @AuraEnabled public Datetime endTime { get; set; }
        @AuraEnabled public Datetime callDateTime { get; set; }
        @AuraEnabled public Boolean isActive { get; set; }
    }

    /*
     * Wrapper used to return call history and pagination details.
     */
    public class CallHistoryResponse {
        @AuraEnabled public List<CallActivityDTO> records { get; set; }
        @AuraEnabled public Integer totalRecords { get; set; }
        @AuraEnabled public Integer currentPage { get; set; }
        @AuraEnabled public Integer totalPages { get; set; }
        @AuraEnabled public Integer pageSize { get; set; }

        public CallHistoryResponse() {
            records = new List<CallActivityDTO>();
            totalRecords = 0;
            currentPage = 1;
            totalPages = 0;
            pageSize = PAGE_SIZE;
        }
    }

    /*
     * Start (inclusive) and end (exclusive) of a date filter.
     */
    private class DateRange {
        public Datetime startDateTime;
        public Datetime endDateTime;

        public DateRange(Datetime startDateTime, Datetime endDateTime) {
            this.startDateTime = startDateTime;
            this.endDateTime = endDateTime;
        }
    }

    /*
     * Method Name : getRecentCall
     * @author     : Srivalli
     * Created Date: 09-12-2026
     *
     * @description: Retrieves the active MCube call of the logged-in
     *               user. When no call is active, returns the most
     *               recent call that started today.
     *
     * @return     : Call details, or null if no call is available.
     */
    @AuraEnabled
    public static CallActivityDTO getRecentCall() {
        try {
            CallActivityDTO activeCall = findActiveCall();
            return activeCall != null ? activeCall : findLatestCallToday();
        } catch (Exception ex) {
            throw buildAuraException(ex);
        }
    }

    /*
     * Method Name : getCallHistory
     * @author     : Srivalli
     * Created Date: 09-12-2026
     *
     * @description: Retrieves call history based on the selected
     *               date filter, sorting option and page number.
     *
     * @param dateFilter    : Last 1 Hour, Today or Yesterday.
     * @param sortBy        : LeadName, CallType, CallStatus,
     *                        DateTime or StartDate.
     * @param sortDirection : ASC or DESC.
     * @param pageNumber    : Requested page number (1-based).
     *
     * @return              : Call history with pagination details.
     */
    @AuraEnabled
    public static CallHistoryResponse getCallHistory(
        String dateFilter,
        String sortBy,
        String sortDirection,
        Integer pageNumber
    ) {
        try {
            CallHistoryResponse response = new CallHistoryResponse();

            Integer requestedPage =
                (pageNumber == null || pageNumber < 1) ? 1 : pageNumber;
            response.currentPage = requestedPage;

            DateRange range = resolveDateRange(dateFilter);

            Map<String, Object> binds = new Map<String, Object>{
                'startDateTime' => range.startDateTime,
                'endDateTime'   => range.endDateTime
            };

            String fromWhere =
                ' FROM Call_Details__c' +
                ' WHERE Start_Time__c >= :startDateTime' +
                ' AND Start_Time__c < :endDateTime';

            /*
             * Count matching records before retrieving the page.
             */
            response.totalRecords = Database.countQueryWithBinds(
                'SELECT COUNT()' + fromWhere,
                binds,
                AccessLevel.USER_MODE
            );

            if (response.totalRecords == 0) {
                return response;
            }

            response.totalPages =
                (response.totalRecords + PAGE_SIZE - 1) / PAGE_SIZE;

            /*
             * Return an empty page for page numbers outside the
             * available range. The LWC moves back to the last page.
             */
            if (requestedPage > response.totalPages) {
                return response;
            }

            Integer offsetValue = (requestedPage - 1) * PAGE_SIZE;

            if (offsetValue > MAX_SOQL_OFFSET) {
                throw new AuraHandledException(
                    'Too many calls to page through. Choose a shorter period.'
                );
            }

            binds.put('pageSize', PAGE_SIZE);
            binds.put('offsetValue', offsetValue);

            /*
             * Lead details come from the relationship query, so there
             * are no SOQL queries inside a loop.
             */
            String queryString =
                'SELECT ' + CALL_FIELDS +
                fromWhere +
                buildOrderBy(sortBy, sortDirection) +
                ' LIMIT :pageSize OFFSET :offsetValue';

            List<Call_Details__c> callRecords = Database.queryWithBinds(
                queryString,
                binds,
                AccessLevel.USER_MODE
            );

            for (Call_Details__c callRecord : callRecords) {
                response.records.add(
                    buildCallDTO(callRecord, callRecord.End_Time__c == null)
                );
            }

            return response;

        } catch (Exception ex) {
            throw buildAuraException(ex);
        }
    }

    /*
     * Returns the call referenced by the user's active MCube call ID,
     * provided it has not ended yet.
     */
    private static CallActivityDTO findActiveCall() {

        List<User> currentUsers = [
            SELECT Active_MCube_Call_Details_ID__c
            FROM User
            WHERE Id = :UserInfo.getUserId()
            WITH USER_MODE
            LIMIT 1
        ];

        if (currentUsers.isEmpty()) {
            return null;
        }

        String activeCallId =
            currentUsers[0].Active_MCube_Call_Details_ID__c;

        if (String.isBlank(activeCallId)) {
            return null;
        }

        List<Call_Details__c> activeCalls = [
            SELECT Id, Call_Id__c, Call_Type__c, Status__c,
                   Start_Time__c, End_Time__c, Lead__c,
                   Lead__r.Name, Lead__r.MobilePhone, Lead__r.Status
            FROM Call_Details__c
            WHERE Call_Id__c = :activeCallId
            AND End_Time__c = null
            WITH USER_MODE
            ORDER BY Start_Time__c DESC
            LIMIT 1
        ];

        return activeCalls.isEmpty()
            ? null
            : buildCallDTO(activeCalls[0], true);
    }

    /*
     * Returns the call with the latest start time today.
     */
    private static CallActivityDTO findLatestCallToday() {

        DateRange today = resolveDateRange(null);
        Datetime startDateTime = today.startDateTime;
        Datetime endDateTime = today.endDateTime;

        List<Call_Details__c> latestCalls = [
            SELECT Id, Call_Id__c, Call_Type__c, Status__c,
                   Start_Time__c, End_Time__c, Lead__c,
                   Lead__r.Name, Lead__r.MobilePhone, Lead__r.Status
            FROM Call_Details__c
            WHERE Start_Time__c >= :startDateTime
            AND Start_Time__c < :endDateTime
            WITH USER_MODE
            ORDER BY Start_Time__c DESC, Id DESC
            LIMIT 1
        ];

        return latestCalls.isEmpty()
            ? null
            : buildCallDTO(latestCalls[0], latestCalls[0].End_Time__c == null);
    }

    /*
     * Converts the date filter into a time range in the user's
     * time zone. Unknown or blank filters default to Today.
     */
    private static DateRange resolveDateRange(String dateFilter) {

        Date todayDate = Date.today();
        Datetime startOfToday =
            Datetime.newInstance(todayDate, Time.newInstance(0, 0, 0, 0));

        if (dateFilter == FILTER_LAST_HOUR) {
            Datetime nowTime = System.now();
            return new DateRange(nowTime.addHours(-1), nowTime);
        }

        if (dateFilter == FILTER_YESTERDAY) {
            return new DateRange(startOfToday.addDays(-1), startOfToday);
        }

        return new DateRange(startOfToday, startOfToday.addDays(1));
    }

    /*
     * Builds the ORDER BY clause from whitelisted values only.
     * Start_Time__c and Id are added as tie-breakers so records do
     * not repeat or go missing between pages.
     */
    private static String buildOrderBy(String sortBy, String sortDirection) {

        String orderByField = SORT_FIELD_MAP.containsKey(sortBy)
            ? SORT_FIELD_MAP.get(sortBy)
            : DEFAULT_SORT_FIELD;

        String orderDirection = SORT_ASC.equalsIgnoreCase(sortDirection)
            ? SORT_ASC
            : SORT_DESC;

        String orderBy =
            ' ORDER BY ' + orderByField + ' ' + orderDirection + ' NULLS LAST';

        if (orderByField != DEFAULT_SORT_FIELD) {
            orderBy += ', Start_Time__c DESC';
        }

        return orderBy + ', Id ASC';
    }

    /*
     * Method Name : buildCallDTO
     * @author     : Srivalli
     * Created Date: 09-12-2026
     *
     * @description: Converts a Call_Details__c record into the
     *               DTO structure required by the LWC.
     *
     * @param callRecord : Call detail record.
     * @param isActive   : Indicates whether this is an active call.
     *
     * @return           : CallActivityDTO.
     */
    private static CallActivityDTO buildCallDTO(
        Call_Details__c callRecord,
        Boolean isActive
    ) {

        CallActivityDTO dto = new CallActivityDTO();

        dto.callRecordId = callRecord.Id;
        dto.mcubeCallId = callRecord.Call_Id__c;
        dto.leadId = callRecord.Lead__c;
        dto.callType = callRecord.Call_Type__c;
        dto.callStatus = callRecord.Status__c;
        dto.startTime = callRecord.Start_Time__c;
        dto.endTime = callRecord.End_Time__c;

        /*
         * End Time when available, otherwise Start Time.
         */
        dto.callDateTime = callRecord.End_Time__c != null
            ? callRecord.End_Time__c
            : callRecord.Start_Time__c;

        dto.isActive = isActive;

        if (callRecord.Lead__c != null && callRecord.Lead__r != null) {
            dto.leadName = callRecord.Lead__r.Name;
            dto.leadMobile = callRecord.Lead__r.MobilePhone;
            dto.leadStatus = callRecord.Lead__r.Status;
        }

        return dto;
    }

    /*
     * Wraps any exception in an AuraHandledException so the LWC
     * receives a readable message.
     */
    private static AuraHandledException buildAuraException(Exception ex) {

        System.debug(
            LoggingLevel.ERROR,
            'MCubeCallActivityService: ' + ex.getMessage() +
            '\n' + ex.getStackTraceString()
        );

        String message = ex instanceof AuraHandledException
            ? ex.getMessage()
            : 'Unable to load call activity: ' + ex.getMessage();

        AuraHandledException auraException = new AuraHandledException(message);
        auraException.setMessage(message);
        return auraException;
    }
}