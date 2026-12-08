/***************************************************************
 *  Class Name   : BusinessTypeAgingBatchTest
 *  Company      : Fingertipplus
 *  Author       : Dhanush
 *  Tests        : BusinessTypeAgingBatch
 ***************************************************************/
@isTest
public class BusinessTypeAgingBatchTest {

    /** A deal in an open stage; tests move it to Invoiced to win it. */
    public static Opportunity newDeal(Id accountId, Date closeDate) {
        Contact con = new Contact(LastName = 'TestContact');
        insert con;
        return new Opportunity(
            Name                   = 'Business Type Test Deal',
            AccountId              = accountId,
            Contact__c             = con.Id,
            Expected_Start_Date__c = Date.today().addDays(1),
            End_Date__c            = Date.today().addDays(2),
            CSDM_Lead__c           = 'Lishika',
            Amount                 = 1000,
            StageName              = 'Needs Analysis',
            CloseDate              = closeDate,
            Pipeline__c            = 'Deal Pipeline',
            Product__c             = 'Techademy',
            Solution_Manager__c    = 'Sree Priyanka',
            Technical_Architect__c = 'Sameer',
            Delivery_CSM__c        = 'Aathif Fahad K',
            Mode__c                = 'Platform Only',
            PO_Status__c           = 'Pending',
            Line_of_Business__c    = 'Techademy: LMS Only'
        );
    }

    @isTest
    static void batchClassifiesAllAccounts() {
        AccountBusinessTypeHandler.setting = new Business_Type_Setting__mdt(
            Window_Start__c = Date.today().addYears(-3), Window_End__c = Date.today().addYears(-1),
            New_Business_Months__c = 6);

        Account inWindow = new Account(Name = 'In Window');
        Account recent = new Account(Name = 'Recent', Business_Type__c = AccountBusinessTypeHandler.EXISTING);
        Account aged = new Account(Name = 'Aged');
        Account noDeals = new Account(Name = 'No Deals', Business_Type__c = AccountBusinessTypeHandler.EXISTING);
        insert new List<Account>{ inWindow, recent, aged, noDeals };

        List<Opportunity> deals = new List<Opportunity>{
            newDeal(inWindow.Id, Date.today().addYears(-2)),
            newDeal(recent.Id, Date.today()),
            newDeal(aged.Id, Date.today().addMonths(-7))
        };
        insert deals;
        for (Opportunity opp : deals) {
            opp.StageName = 'Invoiced';
        }
        update deals;

        Test.startTest();
        new BusinessTypeAgingBatch().execute((SchedulableContext) null);
        Test.stopTest();

        Map<Id, Account> result = new Map<Id, Account>([SELECT Business_Type__c FROM Account]);
        Assert.areEqual(AccountBusinessTypeHandler.EXISTING, result.get(inWindow.Id).Business_Type__c);
        Assert.areEqual(AccountBusinessTypeHandler.NEW_BUSINESS, result.get(recent.Id).Business_Type__c);
        Assert.areEqual(AccountBusinessTypeHandler.EXISTING, result.get(aged.Id).Business_Type__c);
        Assert.areEqual(AccountBusinessTypeHandler.NEW_BUSINESS, result.get(noDeals.Id).Business_Type__c);
    }
}