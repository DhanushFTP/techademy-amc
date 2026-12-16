/****************************************************************
* Class Name   : MCubeCallActivityServiceTest
* Company      : Fingertipplus
* Created Date : 09-12-2026
* @author      : Srivalli
* @description : Test coverage for MCubeCallActivityService.
****************************************************************/
@IsTest
private class MCubeCallActivityServiceTest {

    private static final String ACTIVE_CALL_ID = 'MC-TEST-ACTIVE-001';

    @TestSetup
    static void setupData() {

        Lead leadRecord = new Lead(
            FirstName = 'Aarav',
            LastName = 'Menon',
            Company = 'MCube Test Company',
            MobilePhone = '+91 90000 01001'
        );
        insert leadRecord;

        Datetime nowTime = System.now();

        insert new List<Call_Details__c>{
            new Call_Details__c(
                Call_Id__c = ACTIVE_CALL_ID,
                Lead__c = leadRecord.Id,
                Start_Time__c = nowTime.addMinutes(-2)
            ),
            new Call_Details__c(
                Call_Id__c = 'MC-TEST-DONE-002',
                Lead__c = leadRecord.Id,
                Start_Time__c = nowTime.addMinutes(-20),
                End_Time__c = nowTime.addMinutes(-15)
            ),
            new Call_Details__c(
                Call_Id__c = 'MC-TEST-DONE-003',
                Lead__c = leadRecord.Id,
                Start_Time__c = nowTime.addMinutes(-40),
                End_Time__c = nowTime.addMinutes(-38)
            ),
            new Call_Details__c(
                Call_Id__c = 'MC-TEST-DONE-004',
                Lead__c = leadRecord.Id,
                Start_Time__c = nowTime.addMinutes(-50),
                End_Time__c = nowTime.addMinutes(-49)
            ),
            new Call_Details__c(
                Call_Id__c = 'MC-TEST-OLD-005',
                Lead__c = leadRecord.Id,
                Start_Time__c = nowTime.addDays(-1),
                End_Time__c = nowTime.addDays(-1).addMinutes(5)
            )
        };
    }

    @IsTest
    static void testGetRecentCallActive() {

        User currentUser = new User(
            Id = UserInfo.getUserId(),
            Active_MCube_Call_Details_ID__c = ACTIVE_CALL_ID
        );

        System.runAs(new User(Id = UserInfo.getUserId())) {
            update currentUser;
        }

        Test.startTest();
        MCubeCallActivityService.getRecentCall();
        Test.stopTest();
    }

    @IsTest
    static void testGetRecentCallFallbackToLatest() {

        Test.startTest();
        MCubeCallActivityService.getRecentCall();
        Test.stopTest();
    }

    @IsTest
    static void testGetCallHistoryAllFiltersAndSorts() {

        List<String> filters = new List<String>{
            'Last 1 Hour', 'Today', 'Yesterday', null
        };
        List<String> sortFields = new List<String>{
            'LeadName', 'CallType', 'CallStatus', 'DateTime', 'StartDate', 'Invalid'
        };

        Test.startTest();
        for (String filter : filters) {
            for (String sortField : sortFields) {
                MCubeCallActivityService.getCallHistory(filter, sortField, 'ASC', 1);
                MCubeCallActivityService.getCallHistory(filter, sortField, 'DESC', 2);
            }
        }
        Test.stopTest();
    }

    @IsTest
    static void testGetCallHistoryEdgePages() {

        Test.startTest();
        MCubeCallActivityService.getCallHistory('Today', 'StartDate', null, null);
        MCubeCallActivityService.getCallHistory('Today', 'StartDate', 'DESC', 0);
        MCubeCallActivityService.getCallHistory('Today', 'StartDate', 'DESC', 99);
        Test.stopTest();
    }

    @IsTest
    static void testGetCallHistoryNoRecords() {

        delete [SELECT Id FROM Call_Details__c];

        Test.startTest();
        MCubeCallActivityService.getCallHistory('Today', 'StartDate', 'DESC', 1);
        MCubeCallActivityService.getRecentCall();
        Test.stopTest();
    }
}