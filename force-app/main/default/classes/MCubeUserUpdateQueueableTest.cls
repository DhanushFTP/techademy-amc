/****************************************************************
* Class Name   : MCubeUserUpdateQueueableTest
* Company      : Fingertipplus
* Created Date : 09-12-2026
* @author      : Srivalli
* Used By      : MCubeUserUpdateQueueable
* @description : Test class for verifying that the Queueable
*                updates the Salesforce User record with the
*                MCube Call ID.
****************************************************************/
@isTest
private class MCubeUserUpdateQueueableTest {

    @isTest
    static void testUserUpdatedWithMCubeCallId() {

        // Create a test Salesforce User.
        Profile p = [
            SELECT Id
            FROM Profile
            WHERE UserType = 'Standard'
            LIMIT 1
        ];

        User testUser = new User(
            FirstName = 'MCube',
            LastName = 'Test',
            Alias = 'mctest',
            Email = 'mcubetest@example.com',
            Username = 'mcubetest' + System.currentTimeMillis() + '@example.com',
            ProfileId = p.Id,
            TimeZoneSidKey = 'Asia/Kolkata',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            MobilePhone = '9876500000',
            Phone = '9876500000',
            IsActive = true
        );
        insert testUser;

        // MCube Call ID to be stored.
        String mcubeCallId = 'TestIC006';

        Test.startTest();

        // Call the Queueable class.
        Id jobId = System.enqueueJob(
            new MCubeUserUpdateQueueable(
                testUser.Id,
                mcubeCallId
            )
        );

        Test.stopTest();

        // Verify the Queueable job completed.
        AsyncApexJob job = [
            SELECT Id, Status
            FROM AsyncApexJob
            WHERE Id = :jobId
        ];

        System.assertEquals(
            'Completed',
            job.Status,
            'Queueable job should complete successfully.'
        );

        // Verify the User field was updated.
        User updatedUser = [
            SELECT Id, Active_MCube_Call_Details_ID__c
            FROM User
            WHERE Id = :testUser.Id
        ];

        System.assertEquals(
            mcubeCallId,
            updatedUser.Active_MCube_Call_Details_ID__c,
            'User field should contain the MCube Call ID.'
        );
    }
}