/**
 * @description       : REST API to create or update Campaign records in bulk.
 *                      Endpoint : POST /services/apexrest/CampaignCreationOrUpdation
 *
 *                      Matching logic (per record):
 *                        1. recordId provided           -> UPDATE that Campaign
 *                        2. No recordId, name matches   -> UPDATE existing Campaign (avoids duplicates)
 *                        3. No recordId, no match       -> CREATE new Campaign
 *                      Blank / null values are not written (existing values are never wiped).
 *                      Partial success: one failed record does not roll back the others.
 *
 *                      Sample request:
 *                      {
 *                        "records": [
 *                          { "rowReference": "2", "name": "Diwali Property Expo 2026",
 *                            "campaignType": "Trade Show", "status": "Planned",
 *                            "startDate": "2026-12-05", "endDate": "2026-12-07", "isActive": true,
 *                            "budgetedCost": 250000, "expectedRevenue": 5000000,
 *                            "expectedResponse": 8, "numberSent": 1200,
 *                            "impressions": 0, "clicks": 0, "spends": 0 }
 *                        ]
 *                      }
 * @author            : Naveen Kumar R
 * @group             : Integration
 * @created on        : 26-11-2026
 * @last modified on  : 26-11-2026
 * @last modified by  : Naveen Kumar R
 * Modifications Log
 * Ver   Date         Author           Modification
 * 1.0   26-11-2026   Naveen Kumar R   Initial Version
 * 1.1   26-11-2026   Naveen Kumar R   Changed to without sharing (system context for integration user)
 **/
@RestResource(urlMapping='/CampaignCreationOrUpdation/*')
global without sharing class CampaignCreationOrUpdationAPI {

    private static final Integer MAX_RECORDS = 200;

    /* ======================== Request model ======================== */

    public class CampaignRequest {
        public List<CampaignRecord> records;
    }

    public class CampaignRecord {
        public String  rowReference;      // client reference, echoed in response
        public String  recordId;          // Campaign Id (for update)
        public String  name;
        public String  campaignType;
        public String  status;
        public Date    startDate;         // yyyy-MM-dd
        public Date    endDate;           // yyyy-MM-dd
        public Boolean isActive;
        public Decimal budgetedCost;
        public Decimal actualCost;
        public Decimal expectedRevenue;
        public Decimal expectedResponse;  // 8 = 8%
        public Integer numberSent;
        public String  description;
        public Decimal impressions;       // Impressions__c
        public Decimal clicks;            // Clicks__c
        public Decimal spends;            // Spends__c
    }

    /* ======================== Endpoint ======================== */

    @HttpPost
    global static void doPost() {
        CampaignRequest request;
        try {
            request = (CampaignRequest) JSON.deserialize(
                RestContext.request.requestBody.toString(), CampaignRequest.class);
        } catch (Exception ex) {
            IntegrationAPIResponse.sendError(400, 'Invalid request body: ' + ex.getMessage());
            return;
        }

        String validationError = IntegrationAPIResponse.validateBatch(
            request == null ? null : request.records, MAX_RECORDS);
        if (validationError != null) {
            IntegrationAPIResponse.sendError(400, validationError);
            return;
        }

        try {
            IntegrationAPIResponse.send(200, processCampaigns(request.records));
        } catch (Exception ex) {
            IntegrationAPIResponse.sendError(500, 'Unexpected error: ' + ex.getMessage());
        }
    }

    /* ======================== Processing ======================== */

    @TestVisible
    private static IntegrationAPIResponse processCampaigns(List<CampaignRecord> records) {
        IntegrationAPIResponse response = new IntegrationAPIResponse(records.size());

        // 1. Find existing campaigns by name for records without recordId
        Map<String, Id> existingByName = findExistingByName(records);

        // 2. Validate and split into insert / update lists
        List<Campaign> toInsert = new List<Campaign>();
        List<Integer>  insertIndex = new List<Integer>();
        List<Campaign> toUpdate = new List<Campaign>();
        List<Integer>  updateIndex = new List<Integer>();
        Set<String>    namesInRequest = new Set<String>();
        Set<Id>        idsInRequest = new Set<Id>();

        for (Integer i = 0; i < records.size(); i++) {
            CampaignRecord rec = records[i];
            if (rec == null) {
                response.markFailure(i, 'Record is empty.');
                continue;
            }
            response.get(i).rowReference = rec.rowReference;

            Id targetId;
            if (String.isNotBlank(rec.recordId)) {
                targetId = IntegrationAPIResponse.toId(rec.recordId, Campaign.SObjectType);
                if (targetId == null) {
                    response.markFailure(i, 'Invalid Campaign recordId: ' + rec.recordId);
                    continue;
                }
            } else {
                if (String.isBlank(rec.name)) {
                    response.markFailure(i, 'name is required.');
                    continue;
                }
                String key = rec.name.trim().toLowerCase();
                if (namesInRequest.contains(key)) {
                    response.markFailure(i, 'Duplicate campaign name in request: ' + rec.name);
                    continue;
                }
                namesInRequest.add(key);
                targetId = existingByName.get(key);
            }

            if (targetId != null && idsInRequest.contains(targetId)) {
                response.markFailure(i, 'Same Campaign sent more than once in request: ' + targetId);
                continue;
            }

            Campaign camp = buildCampaign(rec);
            if (targetId != null) {
                idsInRequest.add(targetId);
                camp.Id = targetId;
                toUpdate.add(camp);
                updateIndex.add(i);
            } else {
                toInsert.add(camp);
                insertIndex.add(i);
            }
        }

        // 3. DML with partial success
        applyResults(Database.insert(toInsert, false), insertIndex, 'Created', response);
        applyResults(Database.update(toUpdate, false), updateIndex, 'Updated', response);

        response.finalizeSummary();
        return response;
    }

    private static Map<String, Id> findExistingByName(List<CampaignRecord> records) {
        Set<String> names = new Set<String>();
        for (CampaignRecord rec : records) {
            if (rec != null && String.isBlank(rec.recordId) && String.isNotBlank(rec.name)) {
                names.add(rec.name.trim());
            }
        }

        Map<String, Id> existingByName = new Map<String, Id>();
        if (names.isEmpty()) {
            return existingByName;
        }
        for (Campaign camp : [SELECT Id, Name FROM Campaign WHERE Name IN :names ORDER BY CreatedDate ASC]) {
            String key = camp.Name.toLowerCase();
            if (!existingByName.containsKey(key)) {
                existingByName.put(key, camp.Id);    // oldest match wins
            }
        }
        return existingByName;
    }

    /**
     * @description Maps request values to Campaign fields. Only non-blank values are set.
     **/
    private static Campaign buildCampaign(CampaignRecord rec) {
        Campaign camp = new Campaign();
        if (String.isNotBlank(rec.name))         { camp.Name = rec.name.trim(); }
        if (String.isNotBlank(rec.campaignType)) { camp.Type = rec.campaignType; }
        if (String.isNotBlank(rec.status))       { camp.Status = rec.status; }
        if (rec.startDate != null)               { camp.StartDate = rec.startDate; }
        if (rec.endDate != null)                 { camp.EndDate = rec.endDate; }
        if (rec.isActive != null)                { camp.IsActive = rec.isActive; }
        if (rec.budgetedCost != null)            { camp.BudgetedCost = rec.budgetedCost; }
        if (rec.actualCost != null)              { camp.ActualCost = rec.actualCost; }
        if (rec.expectedRevenue != null)         { camp.ExpectedRevenue = rec.expectedRevenue; }
        if (rec.expectedResponse != null)        { camp.ExpectedResponse = rec.expectedResponse; }
        if (rec.numberSent != null)              { camp.NumberSent = rec.numberSent; }
        if (String.isNotBlank(rec.description))  { camp.Description = rec.description; }
        if (rec.impressions != null)             { camp.Impressions__c = rec.impressions; }
        if (rec.clicks != null)                  { camp.Clicks__c = rec.clicks; }
        if (rec.spends != null)                  { camp.Spends__c = rec.spends; }
        return camp;
    }

    private static void applyResults(List<Database.SaveResult> saveResults, List<Integer> indexes,
                                     String action, IntegrationAPIResponse response) {
        for (Integer i = 0; i < saveResults.size(); i++) {
            Database.SaveResult sr = saveResults[i];
            if (sr.isSuccess()) {
                response.markSuccess(indexes[i], action, sr.getId());
            } else {
                response.markFailure(indexes[i], IntegrationAPIResponse.errorText(sr.getErrors()));
            }
        }
    }
}