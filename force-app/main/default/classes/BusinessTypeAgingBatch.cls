/***************************************************************
 *  Class Name   : BusinessTypeAgingBatch
 *  Company      : Fingertipplus
 *  Author       : Dhanush
 *  Description  : Recalculates Business Type for every Account (backfill + daily schedule).
 *                 - Existing if it has a won deal closed between AccountBusinessTypeHandler.existingFrom()
 *                   and existingTo() (inside the window, or after it and older than New Business Months).
 *                 - Otherwise New Business.
 *                 Backfill : Database.executeBatch(new BusinessTypeAgingBatch());
 *                 Schedule : System.schedule('Business Type Aging', '0 0 1 * * ?', new BusinessTypeAgingBatch());
 *
 * Change Log:
 * -----------------------------------------------------------------------------
 * Ver | Author          | Date       | Description
 * -----------------------------------------------------------------------------
 * 1.0 | Dhanush V       | 19-11-2026 | Initial version: daily batch / schedule
 *     |                 |            | that recalculates Business Type for all
 *     |                 |            | Accounts from the Business_Type_Setting__mdt
 *     |                 |            | window and New Business Months. Also used
 *     |                 |            | as the one-time backfill.
 * -----------------------------------------------------------------------------
 ***************************************************************/
public without sharing class BusinessTypeAgingBatch implements Database.Batchable<SObject>, Schedulable {

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Set<String> wonStages = OpportunityAlertEmailHandler.STAGES_WON;
        Date fromDate = AccountBusinessTypeHandler.existingFrom();
        Date toDate = AccountBusinessTypeHandler.existingTo();
        return Database.getQueryLocator([
            SELECT Id, Business_Type__c,
                (SELECT Id FROM Opportunities
                 WHERE StageName IN :wonStages AND CloseDate >= :fromDate AND CloseDate <= :toDate
                 LIMIT 1)
            FROM Account
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        List<Account> changed = new List<Account>();
        for (Account acc : scope) {
            String type = acc.Opportunities.isEmpty()
                ? AccountBusinessTypeHandler.NEW_BUSINESS
                : AccountBusinessTypeHandler.EXISTING;
            if (acc.Business_Type__c != type) {
                changed.add(new Account(Id = acc.Id, Business_Type__c = type));
            }
        }
        update changed;
    }

    public void finish(Database.BatchableContext bc) {
    }

    public void execute(SchedulableContext sc) {
        Database.executeBatch(this);
    }
}