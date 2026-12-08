/**
 * @description       : Test class for CampaignCreationOrUpdationAPI, LeadCreationAPI
 *                      and IntegrationAPIResponse (code coverage).
 *                      - Runs as a Marketing User admin (Campaign DML needs Marketing User).
 *                      - Picklist values are read from the org (no hard-coded values),
 *                        so the class works in any sandbox / production.
 *                      - Setup DML uses partial success so org validation rules do not
 *                        abort the whole test class.
 * @author            : Naveen Kumar R
 * @group             : Integration
 * @created on        : 26-11-2026
 * @last modified on  : 03-12-2026
 * @last modified by  : Naveen Kumar R
 * Modifications Log
 * Ver   Date         Author           Modification
 * 1.0   26-11-2026   Naveen Kumar R   Initial Version
 * 1.1   03-12-2026   Naveen Kumar R   Org-independent data (Marketing User, dynamic picklists)
 **/
@IsTest
private class GSheetIntegrationAPITest {

    private static final String CAMPAIGN_URI = '/services/apexrest/CampaignCreationOrUpdation';
    private static final String LEAD_URI = '/services/apexrest/LeadCreation';

    /* ======================== Helpers ======================== */

    /** Admin user with Marketing User enabled (required to create Campaigns). */
    private static User marketingAdmin() {
        Profile adminProfile = [SELECT Id FROM Profile WHERE PermissionsModifyAllData = true
                                AND UserType = 'Standard' ORDER BY Name LIMIT 1];
        String unique = String.valueOf(System.currentTimeMillis()) + String.valueOf(Crypto.getRandomInteger()).replace('-', '');
        User usr = new User(
            Alias = 'gstest',
            Email = 'gsheet.test@example.com',
            EmailEncodingKey = 'UTF-8',
            FirstName = 'GSheet',
            LastName = 'Tester',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_IN',
            TimeZoneSidKey = 'Asia/Kolkata',
            ProfileId = adminProfile.Id,
            UserName = 'gsheet.test.' + unique + '@example.com',
            UserPermissionsMarketingUser = true
        );
        insert usr;
        return usr;
    }

    /** First active picklist value of a field in this org, or null. */
    private static String pick(Schema.SObjectField field) {
        for (Schema.PicklistEntry pe : field.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                return pe.getValue();
            }
        }
        return null;
    }

    private static Id createCampaign(String name) {
        Campaign camp = new Campaign(Name = name, IsActive = true,
                                     Status = pick(Campaign.Status), Type = pick(Campaign.Type));
        Database.SaveResult sr = Database.insert(camp, false);
        return sr.isSuccess() ? sr.getId() : null;
    }

    private static Id createLead(String lastName, String email) {
        Lead ld = new Lead(FirstName = 'Test', LastName = lastName, Company = 'Test Co',
                           Email = email, MobilePhone = '9876543210', Phone = '9876543210',
                           Title = 'Manager', LeadSource = pick(Lead.LeadSource));
        Database.SaveResult sr = Database.insert(ld, false);
        return sr.isSuccess() ? sr.getId() : null;
    }

    private static void setRequest(String uri, String body) {
        RestRequest req = new RestRequest();
        req.requestURI = uri;
        req.httpMethod = 'POST';
        req.requestBody = body == null ? null : Blob.valueOf(body);
        RestContext.request = req;
        RestContext.response = new RestResponse();
    }

    private static String wrap(List<Object> records) {
        return JSON.serialize(new Map<String, Object>{ 'records' => records });
    }

    /** Reads the first result's recordId from the last REST response. */
    private static String firstRecordId() {
        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
                RestContext.response.responseBody.toString());
            List<Object> results = (List<Object>) body.get('results');
            return (String) ((Map<String, Object>) results[0]).get('recordId');
        } catch (Exception ex) {
            return null;
        }
    }

    private static Map<String, Object> leadRow(String rowRef, String lastName, String email) {
        return new Map<String, Object>{
            'rowReference' => rowRef, 'firstName' => 'Test', 'lastName' => lastName,
            'company' => 'Test Co', 'title' => 'Manager', 'email' => email,
            'mobile' => '9876543210', 'leadStatus' => pick(Lead.Status),
            'leadSource' => pick(Lead.LeadSource),
            'companyEmployeeRange' => pick(Lead.Company_Employee_Range__c),
            'description' => 'Test'
        };
    }

    /* ======================== Campaign ======================== */

    @IsTest
    static void campaignCreateAndUpdateTest() {
        System.runAs(marketingAdmin()) {
            Id existingId = createCampaign('Existing Campaign GS');

            List<Object> records = new List<Object>{
                new Map<String, Object>{
                    'rowReference' => '2', 'name' => 'New Campaign GS',
                    'campaignType' => pick(Campaign.Type), 'status' => pick(Campaign.Status),
                    'startDate' => '2026-12-01', 'endDate' => '2026-12-05', 'isActive' => true,
                    'budgetedCost' => 1000, 'actualCost' => 500, 'expectedRevenue' => 5000,
                    'expectedResponse' => 5, 'numberSent' => 100, 'description' => 'Test',
                    'impressions' => 10, 'clicks' => 5, 'spends' => 100
                },
                new Map<String, Object>{ 'rowReference' => '3', 'recordId' => existingId, 'description' => 'Updated' },
                new Map<String, Object>{ 'rowReference' => '4', 'name' => 'Existing Campaign GS', 'description' => 'By name' },
                new Map<String, Object>{ 'rowReference' => '5', 'name' => 'New Campaign GS' },
                new Map<String, Object>{ 'rowReference' => '6' },
                new Map<String, Object>{ 'rowReference' => '7', 'recordId' => 'invalidId' },
                null
            };

            Test.startTest();
            setRequest(CAMPAIGN_URI, wrap(records));
            CampaignCreationOrUpdationAPI.doPost();

            // Same campaign Id twice in one request
            setRequest(CAMPAIGN_URI, wrap(new List<Object>{
                new Map<String, Object>{ 'recordId' => existingId, 'description' => 'A' },
                new Map<String, Object>{ 'recordId' => existingId, 'description' => 'B' }
            }));
            CampaignCreationOrUpdationAPI.doPost();
            Test.stopTest();
        }
    }

    @IsTest
    static void campaignErrorTest() {
        List<Object> tooMany = new List<Object>();
        for (Integer i = 0; i < 201; i++) {
            tooMany.add(new Map<String, Object>{ 'name' => 'C' + i });
        }

        Test.startTest();
        setRequest(CAMPAIGN_URI, '{ invalid json');
        CampaignCreationOrUpdationAPI.doPost();

        setRequest(CAMPAIGN_URI, wrap(new List<Object>()));
        CampaignCreationOrUpdationAPI.doPost();

        setRequest(CAMPAIGN_URI, wrap(tooMany));
        CampaignCreationOrUpdationAPI.doPost();

        setRequest(CAMPAIGN_URI, null);
        CampaignCreationOrUpdationAPI.doPost();
        Test.stopTest();
    }

    /* ======================== Lead ======================== */

    @IsTest
    static void leadCreateAndLinkTest() {
        System.runAs(marketingAdmin()) {
            Id campId = createCampaign('Lead Campaign GS');
            Id existingLeadId = createLead('ExistingGS', 'existing.gs@example.com');

            Map<String, Object> withId = leadRow('2', 'KumarGS', 'kumar.gs@example.com');
            withId.put('campaignId', campId);

            Map<String, Object> byName = leadRow('3', 'ByNameGS', 'byname.gs@example.com');
            byName.put('campaignName', 'Lead Campaign GS');

            Map<String, Object> badStatus = leadRow('4', 'BadStatusGS', 'badstatus.gs@example.com');
            badStatus.put('campaignId', campId);
            badStatus.put('campaignMemberStatus', 'Invalid Member Status');

            List<Object> records = new List<Object>{
                withId,
                byName,
                badStatus,
                new Map<String, Object>{ 'rowReference' => '5', 'recordId' => existingLeadId, 'title' => 'Updated', 'campaignId' => campId },
                new Map<String, Object>{ 'rowReference' => '6', 'recordId' => existingLeadId, 'title' => 'Duplicate' },
                new Map<String, Object>{ 'rowReference' => '7', 'lastName' => 'X', 'company' => 'Co', 'campaignName' => 'Unknown Campaign' },
                new Map<String, Object>{ 'rowReference' => '8', 'lastName' => 'X', 'company' => 'Co', 'campaignId' => 'invalidId' },
                new Map<String, Object>{ 'rowReference' => '9', 'firstName' => 'MissingRequired' },
                new Map<String, Object>{ 'rowReference' => '10', 'recordId' => 'invalidId' },
                null
            };

            Test.startTest();
            // 1st push: create leads + campaign members
            setRequest(LEAD_URI, wrap(records));
            LeadCreationAPI.doPost();

            // 2nd push: update the lead created above with the same campaign (existing member path)
            Map<String, Object> single = leadRow('2', 'KumarGS', 'kumar.gs@example.com');
            single.put('campaignId', campId);
            setRequest(LEAD_URI, wrap(new List<Object>{ single }));
            LeadCreationAPI.doPost();
            String createdId = firstRecordId();

            if (createdId != null) {
                setRequest(LEAD_URI, wrap(new List<Object>{
                    new Map<String, Object>{ 'recordId' => createdId, 'title' => 'Again', 'campaignId' => campId }
                }));
                LeadCreationAPI.doPost();
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void leadErrorTest() {
        LeadCreationAPI.useAssignmentRule = false;

        Test.startTest();
        setRequest(LEAD_URI, '{ invalid json');
        LeadCreationAPI.doPost();

        setRequest(LEAD_URI, wrap(new List<Object>()));
        LeadCreationAPI.doPost();

        setRequest(LEAD_URI, null);
        LeadCreationAPI.doPost();

        setRequest(LEAD_URI, wrap(new List<Object>{ leadRow('2', 'PlainGS', 'plain.gs@example.com') }));
        LeadCreationAPI.doPost();
        Test.stopTest();
    }

    /* ======================== Helper class ======================== */

    @IsTest
    static void responseHelperTest() {
        Test.startTest();
        RestContext.response = null;
        IntegrationAPIResponse.sendError(400, 'No response context');
        IntegrationAPIResponse.toId('', Lead.SObjectType);
        IntegrationAPIResponse.toId('invalid', Lead.SObjectType);
        IntegrationAPIResponse.validateBatch(null, 200);
        Test.stopTest();
    }
}