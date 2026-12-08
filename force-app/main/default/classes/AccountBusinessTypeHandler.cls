/***************************************************************
 *  Class Name   : AccountBusinessTypeHandler
 *  Company      : Fingertipplus
 *  Author       : Dhanush
 *  Used By      : OpportunityTrigger (after insert, after update), BusinessTypeAgingBatch
 *  Description  : Classifies an Account as New Business or Existing when one of its deals is won.
 *                 - A deal is won when it moves into a Won stage (OpportunityAlertEmailHandler.STAGES_WON).
 *                 - Dates come from Business_Type_Setting__mdt 'Default' (no code change to move them).
 *                 - Won deal closed inside the window (Window Start..Window End) -> Existing.
 *                 - Won deal closed after the window and more than New Business Months old -> Existing.
 *                 - Any other win -> New Business, unless the account is already Existing.
 *                 - BusinessTypeAgingBatch re-applies the rule daily, so new wins age into Existing.
 *                 - Last Billed Date is set to the latest won Close Date.
 *                 - Runs without sharing: the deal owner may not have edit access to the Account.
 *
 * Change Log:
 * -----------------------------------------------------------------------------
 * Ver | Author          | Date       | Description
 * -----------------------------------------------------------------------------
 * 1.0 | Dhanush V       | 04-11-2026 | Initial version: New Business / Existing
 *     |                 |            | by April-March financial year (billed in
 *     |                 |            | the 2 prior FYs -> Existing).
 * 1.1 | Dhanush V       | 19-11-2026 | Financial-year rule replaced by the
 *     |                 |            | window in Business_Type_Setting__mdt
 *     |                 |            | (Default). Added existingFrom() /
 *     |                 |            | existingTo() for BusinessTypeAgingBatch.
 *     |                 |            | Removed fiscalYear(), PRIOR_FYS and the
 *     |                 |            | Close Date sort; Last Billed Date now
 *     |                 |            | only moves forward.
 * -----------------------------------------------------------------------------
 ***************************************************************/
public without sharing class AccountBusinessTypeHandler {

    public static final String NEW_BUSINESS = 'New Business';
    public static final String EXISTING = 'Existing';

    //added @dhanush on 19/11/2026- window dates and New Business Months come from this metadata record
    @TestVisible
    private static Business_Type_Setting__mdt setting = Business_Type_Setting__mdt.getInstance('Default');

    //added @dhanush on 19/11/2026- start of the Existing range, shared with BusinessTypeAgingBatch
    /** First Close Date that makes an account Existing. */
    public static Date existingFrom() {
        return setting.Window_Start__c;
    }

    //added @dhanush on 19/11/2026- end of the Existing range, so wins after the window age into Existing
    /** Last Close Date that makes an account Existing: window end, or New Business Months ago if later. */
    public static Date existingTo() {
        Date aged = Date.today().addMonths(-setting.New_Business_Months__c.intValue());
        return aged > setting.Window_End__c ? aged : setting.Window_End__c;
    }

    /**
     * @description Finds deals that just moved into a Won stage and updates their accounts.
     * @param newOpps Trigger.new
     * @param oldMap  Trigger.oldMap (null on insert)
     */
    public static void handleAfterSave(List<Opportunity> newOpps, Map<Id, Opportunity> oldMap) {
        List<Opportunity> wonOpps = new List<Opportunity>();
        Set<Id> accountIds = new Set<Id>();
        for (Opportunity opp : newOpps) {
            Boolean wasWon = oldMap != null
                && OpportunityAlertEmailHandler.STAGES_WON.contains(oldMap.get(opp.Id).StageName);
            if (!wasWon && opp.AccountId != null && opp.CloseDate != null
                    && OpportunityAlertEmailHandler.STAGES_WON.contains(opp.StageName)) {
                wonOpps.add(opp);
                accountIds.add(opp.AccountId);
            }
        }
        if (wonOpps.isEmpty()) {
            return;
        }

        Map<Id, Account> accounts = new Map<Id, Account>(
            [SELECT Id, Last_Billed_Date__c, Business_Type__c FROM Account WHERE Id IN :accountIds]);
        List<Account> changed = classify(wonOpps, accounts);
        if (!changed.isEmpty()) {
            update changed;
        }
    }

    /**
     * @description Applies the won deals to their accounts. Existing always wins, so order doesn't matter.
     * @return The accounts whose Business Type / Last Billed Date changed.
     */
    @TestVisible
    private static List<Account> classify(List<Opportunity> wonOpps, Map<Id, Account> accounts) {
        Date fromDate = existingFrom();
        Date toDate = existingTo();
        Map<Id, Account> changed = new Map<Id, Account>();
        for (Opportunity opp : wonOpps) {
            Account acc = accounts.get(opp.AccountId);
            String before = acc.Business_Type__c;
            Date lastBilled = acc.Last_Billed_Date__c;

            //added @dhanush on 19/11/2026- replaces the financial-year rule: win in range -> Existing,
            //otherwise New Business unless the account is already Existing
            if (opp.CloseDate >= fromDate && opp.CloseDate <= toDate) {
                acc.Business_Type__c = EXISTING;
            } else if (acc.Business_Type__c != EXISTING) {
                acc.Business_Type__c = NEW_BUSINESS;
            }
            //added @dhanush on 19/11/2026- Last Billed Date only moves forward (backdated wins no longer skipped)
            if (lastBilled == null || opp.CloseDate > lastBilled) {
                acc.Last_Billed_Date__c = opp.CloseDate;
            }
            //added @dhanush on 19/11/2026- only update accounts that actually changed
            if (acc.Business_Type__c != before || acc.Last_Billed_Date__c != lastBilled) {
                changed.put(acc.Id, acc);
            }
        }
        return changed.values();
    }
}