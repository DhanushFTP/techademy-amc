/**
 * @description       : REST API to create (or update) Lead records in bulk and link each
 *                      Lead to a Campaign by creating the CampaignMember record.
 *                      Endpoint : POST /services/apexrest/LeadCreation
 *
 *                      Per record:
 *                        1. recordId blank  -> CREATE Lead (Lead Assignment Rule applied)
 *                           recordId filled -> UPDATE that Lead
 *                        2. campaignId (preferred) or campaignName provided
 *                           -> Campaign must exist, else the record is rejected (Lead not saved)
 *                           -> CampaignMember created if the Lead is not already a member
 *                        3. Lead saved but CampaignMember failed -> action = "Partial"
 *                      Blank / null values are not written (existing values are never wiped).
 *
 *                      NOTE: Salesforce does NOT link a Lead to a Campaign automatically when
 *                      records are created via API/Apex. The CampaignMember insert is required.
 *
 *                      Sample request:
 *                      {
 *                        "records": [
 *                          { "rowReference": "2", "firstName": "Ravi", "lastName": "Kumar",
 *                            "company": "Individual", "email": "ravi.kumar@example.com",
 *                            "mobile": "919876543210", "leadStatus": "New",
 *                            "leadSource": "Website", "companyEmployeeRange": "0 - 9",
 *                            "campaignId": "701XXXXXXXXXXXXXXX", "campaignMemberStatus": "Sent" }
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
@RestResource(urlMapping='/LeadCreation/*')
global without sharing class LeadCreationAPI {

    private static final Integer MAX_RECORDS = 200;

    /** Run the active Lead Assignment Rule on Lead creation. */
    @TestVisible
    private static Boolean useAssignmentRule = true;

    /* ======================== Request model ======================== */

    public class LeadRequest {
        public List<LeadRecord> records;
    }

    public class LeadRecord {
        public String rowReference;          // client reference, echoed in response
        public String recordId;              // Lead Id (for update)
        public String firstName;
        public String lastName;
        public String company;
        public String title;
        public String email;
        public String mobile;
        public String leadStatus;
        public String leadSource;
        public String companyEmployeeRange;  // Company_Employee_Range__c
        public String description;
        public String campaignId;            // preferred
        public String campaignName;          // used when campaignId is blank
        public String campaignMemberStatus;  // optional, campaign default used when blank
    }

    /* ======================== Endpoint ======================== */

    @HttpPost
    global static void doPost() {
        LeadRequest request;
        try {
            request = (LeadRequest) JSON.deserialize(
                RestContext.request.requestBody.toString(), LeadRequest.class);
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
            IntegrationAPIResponse.send(200, processLeads(request.records));
        } catch (Exception ex) {
            IntegrationAPIResponse.sendError(500, 'Unexpected error: ' + ex.getMessage());
        }
    }

    /* ======================== Processing ======================== */

    @TestVisible
    private static IntegrationAPIResponse processLeads(List<LeadRecord> records) {
        IntegrationAPIResponse response = new IntegrationAPIResponse(records.size());

        // 1. Resolve campaigns referenced in the request
        CampaignLookup lookup = new CampaignLookup(records);

        // 2. Validate and split into insert / update lists
        List<Lead>    toInsert = new List<Lead>();
        List<Integer> insertIndex = new List<Integer>();
        List<Lead>    toUpdate = new List<Lead>();
        List<Integer> updateIndex = new List<Integer>();
        Map<Integer, Id> campaignForIndex = new Map<Integer, Id>();
        Set<Id> idsInRequest = new Set<Id>();

        for (Integer i = 0; i < records.size(); i++) {
            LeadRecord rec = records[i];
            if (rec == null) {
                response.markFailure(i, 'Record is empty.');
                continue;
            }
            response.get(i).rowReference = rec.rowReference;

            // Campaign validation (reject the Lead if the campaign does not exist)
            Id campaignId;
            if (String.isNotBlank(rec.campaignId)) {
                campaignId = IntegrationAPIResponse.toId(rec.campaignId, Campaign.SObjectType);
                if (campaignId == null || !lookup.byId.contains(campaignId)) {
                    response.markFailure(i, 'Campaign not found for campaignId: ' + rec.campaignId);
                    continue;
                }
            } else if (String.isNotBlank(rec.campaignName)) {
                campaignId = lookup.byName.get(rec.campaignName.trim().toLowerCase());
                if (campaignId == null) {
                    response.markFailure(i, 'Campaign not found: ' + rec.campaignName);
                    continue;
                }
            }

            // Lead Id / required field validation
            Id leadId;
            if (String.isNotBlank(rec.recordId)) {
                leadId = IntegrationAPIResponse.toId(rec.recordId, Lead.SObjectType);
                if (leadId == null) {
                    response.markFailure(i, 'Invalid Lead recordId: ' + rec.recordId);
                    continue;
                }
                if (idsInRequest.contains(leadId)) {
                    response.markFailure(i, 'Same Lead sent more than once in request: ' + leadId);
                    continue;
                }
                idsInRequest.add(leadId);
            } else {
                List<String> missing = new List<String>();
                if (String.isBlank(rec.lastName)) { missing.add('lastName'); }
                if (String.isBlank(rec.company))  { missing.add('company'); }
                if (!missing.isEmpty()) {
                    response.markFailure(i, 'Required: ' + String.join(missing, ', '));
                    continue;
                }
            }

            Lead ld = buildLead(rec);
            if (campaignId != null) {
                campaignForIndex.put(i, campaignId);
            }
            if (leadId != null) {
                ld.Id = leadId;
                toUpdate.add(ld);
                updateIndex.add(i);
            } else {
                toInsert.add(ld);
                insertIndex.add(i);
            }
        }

        // 3. DML with partial success (assignment rule on create only)
        Database.DMLOptions insertOptions = new Database.DMLOptions();
        insertOptions.optAllOrNone = false;
        insertOptions.assignmentRuleHeader.useDefaultRule = useAssignmentRule;

        applyResults(Database.insert(toInsert, insertOptions), insertIndex, 'Created', response);
        applyResults(Database.update(toUpdate, false), updateIndex, 'Updated', response);

        // 4. Link saved Leads to their Campaign
        linkCampaignMembers(records, campaignForIndex, response);

        response.finalizeSummary();
        return response;
    }

    /**
     * @description Creates CampaignMember records for saved Leads that are not yet members.
     **/
    private static void linkCampaignMembers(List<LeadRecord> records, Map<Integer, Id> campaignForIndex,
                                            IntegrationAPIResponse response) {
        Map<Integer, Id> leadForIndex = new Map<Integer, Id>();
        Set<Id> leadIds = new Set<Id>();
        Set<Id> campaignIds = new Set<Id>();

        for (Integer idx : campaignForIndex.keySet()) {
            IntegrationAPIResponse.RecordResult rr = response.get(idx);
            if (rr.success != true || String.isBlank(rr.recordId)) {
                continue;
            }
            Id leadId = Id.valueOf(rr.recordId);
            Id campaignId = campaignForIndex.get(idx);
            rr.campaignId = campaignId;
            leadForIndex.put(idx, leadId);
            leadIds.add(leadId);
            campaignIds.add(campaignId);
        }
        if (leadForIndex.isEmpty()) {
            return;
        }

        // Existing memberships
        Map<String, Id> existingMembers = new Map<String, Id>();
        for (CampaignMember cm : [SELECT Id, LeadId, CampaignId FROM CampaignMember
                                  WHERE LeadId IN :leadIds AND CampaignId IN :campaignIds]) {
            existingMembers.put(memberKey(cm.LeadId, cm.CampaignId), cm.Id);
        }

        // New memberships (one insert per Lead+Campaign pair)
        List<CampaignMember> toInsert = new List<CampaignMember>();
        List<String> insertKeys = new List<String>();
        Map<String, List<Integer>> indexesByKey = new Map<String, List<Integer>>();

        for (Integer idx : leadForIndex.keySet()) {
            Id leadId = leadForIndex.get(idx);
            Id campaignId = campaignForIndex.get(idx);
            String key = memberKey(leadId, campaignId);

            if (existingMembers.containsKey(key)) {
                response.get(idx).campaignMemberId = existingMembers.get(key);
                continue;
            }
            if (!indexesByKey.containsKey(key)) {
                indexesByKey.put(key, new List<Integer>());
                CampaignMember cm = new CampaignMember(LeadId = leadId, CampaignId = campaignId);
                if (String.isNotBlank(records[idx].campaignMemberStatus)) {
                    cm.Status = records[idx].campaignMemberStatus;
                }
                toInsert.add(cm);
                insertKeys.add(key);
            }
            indexesByKey.get(key).add(idx);
        }

        List<Database.SaveResult> saveResults = Database.insert(toInsert, false);
        for (Integer i = 0; i < saveResults.size(); i++) {
            Database.SaveResult sr = saveResults[i];
            for (Integer idx : indexesByKey.get(insertKeys[i])) {
                IntegrationAPIResponse.RecordResult rr = response.get(idx);
                if (sr.isSuccess()) {
                    rr.campaignMemberId = sr.getId();
                } else {
                    rr.success = false;
                    rr.action = 'Partial';
                    rr.message = 'Lead saved. Campaign link failed: ' + IntegrationAPIResponse.errorText(sr.getErrors());
                }
            }
        }
    }

    /**
     * @description Maps request values to Lead fields. Only non-blank values are set.
     **/
    private static Lead buildLead(LeadRecord rec) {
        Lead ld = new Lead();
        if (String.isNotBlank(rec.firstName))            { ld.FirstName = rec.firstName.trim(); }
        if (String.isNotBlank(rec.lastName))             { ld.LastName = rec.lastName.trim(); }
        if (String.isNotBlank(rec.company))              { ld.Company = rec.company.trim(); }
        if (String.isNotBlank(rec.title))                { ld.Title = rec.title; }
        if (String.isNotBlank(rec.email))                { ld.Email = rec.email.trim(); }
        if (String.isNotBlank(rec.mobile))               { ld.MobilePhone = rec.mobile.trim(); }
        if (String.isNotBlank(rec.leadStatus))           { ld.Status = rec.leadStatus; }
        if (String.isNotBlank(rec.leadSource))           { ld.LeadSource = rec.leadSource; }
        if (String.isNotBlank(rec.companyEmployeeRange)) { ld.Company_Employee_Range__c = rec.companyEmployeeRange; }
        if (String.isNotBlank(rec.description))          { ld.Description = rec.description; }
        return ld;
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

    private static String memberKey(Id leadId, Id campaignId) {
        return String.valueOf(leadId) + '|' + String.valueOf(campaignId);
    }

    /**
     * @description Resolves campaigns referenced by Id or Name in a single query.
     **/
    private class CampaignLookup {
        public Set<Id> byId = new Set<Id>();
        public Map<String, Id> byName = new Map<String, Id>();

        public CampaignLookup(List<LeadRecord> records) {
            Set<Id> ids = new Set<Id>();
            Set<String> names = new Set<String>();
            for (LeadRecord rec : records) {
                if (rec == null) {
                    continue;
                }
                if (String.isNotBlank(rec.campaignId)) {
                    Id cid = IntegrationAPIResponse.toId(rec.campaignId, Campaign.SObjectType);
                    if (cid != null) {
                        ids.add(cid);
                    }
                } else if (String.isNotBlank(rec.campaignName)) {
                    names.add(rec.campaignName.trim());
                }
            }
            if (ids.isEmpty() && names.isEmpty()) {
                return;
            }
            for (Campaign camp : [SELECT Id, Name FROM Campaign
                                  WHERE Id IN :ids OR Name IN :names ORDER BY CreatedDate ASC]) {
                byId.add(camp.Id);
                String key = camp.Name.toLowerCase();
                if (!byName.containsKey(key)) {
                    byName.put(key, camp.Id);
                }
            }
        }
    }
}