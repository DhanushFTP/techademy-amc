// Author: Tharun N | Date: 05-10-2026
// Tests for LeadAssignedNotifier: email for a new lead owned by the configured owner,
// no email for other owners, junk leads or later reassignment.
@isTest
public class LeadAssignedNotifierTest {
    // New lead owned by the configured owner -> one email
    @isTest
    public static void sendsEmailForNewLeadAssignedToConfiguredOwner() {
        Id ownerId = (Id) System.Label.Lead_Notify_Owner_User_Id;

        Lead ld = new Lead();
        ld.LastName = 'Notifier Test';
        ld.Company = 'Notifier Test Company';
        ld.LeadSource = 'Website';
        ld.OwnerId = ownerId;

        Test.startTest();
        insert ld;
        Test.stopTest();

        System.assertEquals(1, LeadAssignedNotifier.emailsSent, 'One email should be sent for the new lead');
    }

    // Lead owned by someone else, and a "[not provided]" junk lead -> no email
    @isTest
    public static void noEmailForOtherOwnerOrJunkLead() {
        Lead other = new Lead();
        other.LastName = 'Other Owner Test';
        other.Company = 'Other Company';
        other.OwnerId = UserInfo.getUserId();

        Lead junk = new Lead();
        junk.LastName = '[not provided]';
        junk.Company = '[not provided]';
        junk.OwnerId = (Id) System.Label.Lead_Notify_Owner_User_Id;

        Test.startTest();
        insert new List<Lead>{ other, junk };
        Test.stopTest();

        System.assertEquals(0, LeadAssignedNotifier.emailsSent, 'No email for other owners or junk leads');
    }

    // Existing lead reassigned to the configured owner later -> no email (new leads only)
    @isTest
    public static void noEmailWhenReassignedLater() {
        Lead ld = new Lead();
        ld.LastName = 'Reassign Test';
        ld.Company = 'Reassign Company';
        ld.OwnerId = UserInfo.getUserId();

        Test.startTest();
        insert ld;
        Test.stopTest();

        ld.OwnerId = (Id) System.Label.Lead_Notify_Owner_User_Id;
        update ld;

        System.assertEquals(0, LeadAssignedNotifier.emailsSent, 'New lead owned by another user should not email');
        System.assertEquals(0, Limits.getQueueableJobs(), 'Reassignment of an existing lead should not queue an email');
    }
}