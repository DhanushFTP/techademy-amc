/***************************************************************
 *  Class Name   : AccountBusinessTypeHandlerTest
 *  Company      : Fingertipplus
 *  Author       : Dhanush
 *  Tests        : AccountBusinessTypeHandler
 *  Description  : Test class for AccountBusinessTypeHandler.
 *                 - Covers the window rule, the New Business Months aging, Last Billed Date
 *                   and the trigger path. Uses an in-memory setting so results don't depend on today.
 ***************************************************************/
@isTest
private class AccountBusinessTypeHandlerTest {

    private static final Date WINDOW_START = Date.today().addYears(-3);
    private static final Date WINDOW_END = Date.today().addYears(-1);
    private static Integer idCounter = 1;

    static {
        AccountBusinessTypeHandler.setting = new Business_Type_Setting__mdt(
            Window_Start__c = WINDOW_START, Window_End__c = WINDOW_END, New_Business_Months__c = 6);
    }

    private static Id fakeAccountId() {
        String num = String.valueOf(idCounter++);
        return (Id) (Account.SObjectType.getDescribe().getKeyPrefix() + '0'.repeat(12 - num.length()) + num);
    }

    /** Classifies one won deal for an account. Returns the account, or null if unchanged. */
    private static Account classifyOne(Account acc, Date closeDate) {
        acc.Id = fakeAccountId();
        List<Account> changed = AccountBusinessTypeHandler.classify(
            new List<Opportunity>{ new Opportunity(AccountId = acc.Id, CloseDate = closeDate) },
            new Map<Id, Account>{ acc.Id => acc });
        return changed.isEmpty() ? null : changed[0];
    }

    @isTest
    static void winInsideWindowIsExisting() {
        Assert.areEqual(AccountBusinessTypeHandler.EXISTING, classifyOne(new Account(), WINDOW_START).Business_Type__c);
        Assert.areEqual(AccountBusinessTypeHandler.EXISTING, classifyOne(new Account(), WINDOW_END).Business_Type__c);
    }

    @isTest
    static void recentWinAfterWindowIsNewBusiness() {
        Account acc = classifyOne(new Account(), Date.today());
        Assert.areEqual(AccountBusinessTypeHandler.NEW_BUSINESS, acc.Business_Type__c);
        Assert.areEqual(Date.today(), acc.Last_Billed_Date__c);
    }

    @isTest
    static void recentWinKeepsExisting() {
        Account acc = classifyOne(new Account(Business_Type__c = AccountBusinessTypeHandler.EXISTING), Date.today());
        Assert.areEqual(AccountBusinessTypeHandler.EXISTING, acc.Business_Type__c);
    }

    @isTest
    static void winOlderThanSixMonthsAfterWindowIsExisting() {
        Account acc = classifyOne(new Account(), Date.today().addMonths(-7));
        Assert.areEqual(AccountBusinessTypeHandler.EXISTING, acc.Business_Type__c);
    }

    @isTest
    static void winBeforeWindowIsNewBusiness() {
        Account acc = classifyOne(new Account(), WINDOW_START.addDays(-1));
        Assert.areEqual(AccountBusinessTypeHandler.NEW_BUSINESS, acc.Business_Type__c);
    }

    @isTest
    static void lastBilledDateOnlyMovesForward() {
        Account acc = classifyOne(new Account(Business_Type__c = AccountBusinessTypeHandler.NEW_BUSINESS,
            Last_Billed_Date__c = Date.today()), Date.today().addDays(-1));
        Assert.isNull(acc, 'Older recent win should change nothing');
    }

    @isTest
    static void movingDealToWonStageUpdatesAccount() {
        Account acct = new Account(Name = 'Business Type Test Account');
        insert acct;
        Opportunity opp = BusinessTypeAgingBatchTest.newDeal(acct.Id, Date.today());
        insert opp;

        Test.startTest();
        opp.StageName = 'Invoiced';
        update opp;
        Test.stopTest();

        Account result = [SELECT Business_Type__c, Last_Billed_Date__c FROM Account WHERE Id = :acct.Id];
        Assert.areEqual(AccountBusinessTypeHandler.NEW_BUSINESS, result.Business_Type__c);
        Assert.areEqual(Date.today(), result.Last_Billed_Date__c);
    }
}