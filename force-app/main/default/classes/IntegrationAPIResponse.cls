/**
 * @description       : Common response model and helper methods shared by the
 *                      Google Sheet integration REST APIs
 *                      (CampaignCreationOrUpdationAPI, LeadCreationAPI).
 * @author            : Naveen Kumar R
 * @group             : Integration
 * @created on        : 26-11-2026
 * @last modified on  : 26-11-2026
 * @last modified by  : Naveen Kumar R
 * Modifications Log
 * Ver   Date         Author           Modification
 * 1.0   26-11-2026   Naveen Kumar R   Initial Version
 **/
public inherited sharing class IntegrationAPIResponse {

    public Boolean success;
    public String message;
    public Integer totalRecords;
    public Integer successCount;
    public Integer failureCount;
    public List<RecordResult> results;

    /**
     * @description Creates a response with one result placeholder per request record,
     *              so results are always returned in the same order as the request.
     * @param size  Number of records in the request
     **/
    public IntegrationAPIResponse(Integer size) {
        this.totalRecords = size;
        this.successCount = 0;
        this.failureCount = 0;
        this.results = new List<RecordResult>();
        for (Integer i = 0; i < size; i++) {
            this.results.add(new RecordResult(i));
        }
    }

    /**
     * @description Result of a single record in the request.
     **/
    public class RecordResult {
        public Integer index;              // position of the record in the request (0-based)
        public String rowReference;        // client reference echoed back (e.g. sheet row number)
        public Boolean success;
        public String action;              // Created | Updated | Partial | Failed
        public String recordId;
        public String campaignId;          // Lead API only
        public String campaignMemberId;    // Lead API only
        public String message;

        public RecordResult(Integer index) {
            this.index = index;
            this.success = false;
        }
    }

    public RecordResult get(Integer index) {
        return results[index];
    }

    public void markSuccess(Integer index, String action, Id recordId) {
        RecordResult rr = results[index];
        rr.success = true;
        rr.action = action;
        rr.recordId = recordId;
        rr.message = null;
    }

    public void markFailure(Integer index, String errorMessage) {
        RecordResult rr = results[index];
        rr.success = false;
        rr.action = 'Failed';
        rr.message = errorMessage;
    }

    /**
     * @description Calculates the summary counts. Call once after all processing.
     **/
    public void finalizeSummary() {
        successCount = 0;
        failureCount = 0;
        for (RecordResult rr : results) {
            if (rr.success == true) {
                successCount++;
            } else {
                failureCount++;
            }
        }
        success = (failureCount == 0);
        message = 'Processed ' + totalRecords + ' record(s): ' + successCount + ' succeeded, ' + failureCount + ' failed.';
    }

    /* ======================== Static helpers ======================== */

    /**
     * @description Writes a JSON response to RestContext (null properties suppressed).
     **/
    public static void send(Integer statusCode, Object body) {
        RestResponse res = RestContext.response;
        if (res == null) {
            return;
        }
        res.statusCode = statusCode;
        res.addHeader('Content-Type', 'application/json');
        res.responseBody = Blob.valueOf(JSON.serialize(body, true));
    }

    public static void sendError(Integer statusCode, String errorMessage) {
        IntegrationAPIResponse response = new IntegrationAPIResponse(0);
        response.success = false;
        response.message = errorMessage;
        send(statusCode, response);
    }

    /**
     * @description Validates the request batch size.
     * @return      Error message, or null when valid
     **/
    public static String validateBatch(List<Object> records, Integer maxSize) {
        if (records == null || records.isEmpty()) {
            return 'records is required and cannot be empty.';
        }
        if (records.size() > maxSize) {
            return 'Maximum ' + maxSize + ' records allowed per request. Received: ' + records.size() + '.';
        }
        return null;
    }

    /**
     * @description Converts DML errors into a single readable message.
     **/
    public static String errorText(List<Database.Error> errors) {
        List<String> parts = new List<String>();
        for (Database.Error err : errors) {
            String part = err.getStatusCode() + ': ' + err.getMessage();
            if (err.getFields() != null && !err.getFields().isEmpty()) {
                part += ' [' + String.join(err.getFields(), ', ') + ']';
            }
            parts.add(part);
        }
        return String.join(parts, ' | ');
    }

    /**
     * @description Safely converts a string to an Id of the expected object type.
     * @return      Id, or null when blank / invalid / wrong object type
     **/
    public static Id toId(String value, Schema.SObjectType expectedType) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            Id recordId = Id.valueOf(value.trim());
            return recordId.getSobjectType() == expectedType ? recordId : null;
        } catch (Exception ex) {
            return null;
        }
    }
}