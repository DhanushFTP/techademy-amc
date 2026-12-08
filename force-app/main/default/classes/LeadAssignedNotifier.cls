// Author: Tharun N | Date: 05-10-2026
// Purpose: Emails the configured owner (Custom Label Lead_Notify_Owner_User_Id, currently Tresa)
//          when a NEW lead is assigned to them, with the addresses in Lead_Notify_CC_Emails
//          (currently Rana) in CC. Replaces the email sent by the Lead Assignment Rule for this owner.
// Notes:   - Only new leads (called from leadTrigger after insert); reassignment of existing leads does not email.
//          - Runs as a Queueable so the owner set by the Lead Assignment Rule is already saved when it runs.
//          - Owner, CC addresses and sender are kept in Custom Labels so they can be changed in Setup.
public class LeadAssignedNotifier implements Queueable {

    // Existing Classic email template used for the email wording
    private static final String TEMPLATE_NAME = 'LeadsNewassignmentnotificationSAMPLE';
    // Junk website submissions (Name/Company = "[not provided]") are skipped
    private static final String JUNK_NAME = '[not provided]';

    // Number of emails sent, used by LeadAssignedNotifierTest
    @TestVisible private static Integer emailsSent = 0;

    private Set<Id> leadIds;

    public LeadAssignedNotifier(Set<Id> leadIds) {
        this.leadIds = leadIds;
    }

    // Called from leadTrigger (after insert). Queues one job for the new, non-junk leads.
    // Author: Tharun N | Date: 05-10-2026
    public static void enqueueForNewLeads(List<Lead> newLeads) {
        Set<Id> ids = new Set<Id>();
        for (Lead ld : newLeads) {
            if (ld.LastName != JUNK_NAME) {
                ids.add(ld.Id);
            }
        }
        // A job cannot be queued from another async context or above the queueable limit
        if (!ids.isEmpty() && !System.isFuture() && !System.isBatch() && !System.isQueueable()
                && Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            System.enqueueJob(new LeadAssignedNotifier(ids));
        }
    }

    // Runs after the lead save completes: sends one email per lead now owned by the configured owner
    // Author: Tharun N | Date: 05-10-2026
    public void execute(QueueableContext context) {
        Id ownerId = (Id) System.Label.Lead_Notify_Owner_User_Id;

        // Re-read the leads to get the final owner set by the assignment rule
        List<Lead> leads = [
            SELECT Id, Company
            FROM Lead
            WHERE Id IN :leadIds AND OwnerId = :ownerId AND IsConverted = false
        ];
        if (leads.isEmpty()) return;

        // CC addresses from the custom label (comma separated)
        List<String> ccEmails = new List<String>();
        for (String s : System.Label.Lead_Notify_CC_Emails.split(',')) {
            if (String.isNotBlank(s)) ccEmails.add(s.trim());
        }

        Id templateId;
        for (EmailTemplate t : [SELECT Id FROM EmailTemplate WHERE DeveloperName = :TEMPLATE_NAME LIMIT 1]) {
            templateId = t.Id;
        }

        // Send from the org-wide address in the custom label, so the sender does not depend on who created the lead
        Id senderId;
        for (OrgWideEmailAddress owa : [SELECT Id FROM OrgWideEmailAddress
                                        WHERE Address = :System.Label.Lead_Notify_Sender_Address LIMIT 1]) {
            senderId = owa.Id;
        }

        String baseUrl = URL.getOrgDomainUrl().toExternalForm();
        List<Messaging.SingleEmailMessage> mails = new List<Messaging.SingleEmailMessage>();

        for (Lead ld : leads) {
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            if (templateId != null) {
                // Render the template with this lead's data, then send it to the owner (not to the lead)
                Messaging.SingleEmailMessage rendered = Messaging.renderStoredEmailTemplate(templateId, ld.Id, null);
                mail.setSubject(rendered.getSubject());
                mail.setPlainTextBody(rendered.getPlainTextBody());
                if (rendered.getHtmlBody() != null) mail.setHtmlBody(rendered.getHtmlBody());
            } else {
                // Fallback wording if the template is ever removed
                mail.setSubject('New Lead Assigned: ' + ld.Company);
                mail.setPlainTextBody('A new lead has been assigned to you.\n\n' + baseUrl + '/' + ld.Id);
            }
            mail.setTargetObjectId(ownerId);      // To: owner
            mail.setSaveAsActivity(false);
            if (!ccEmails.isEmpty()) mail.setCcAddresses(ccEmails);   // CC: label addresses
            if (senderId != null) mail.setOrgWideEmailAddressId(senderId);
            mails.add(mail);
        }

        // allOrNone = false: one bad address does not stop the other emails
        Messaging.sendEmail(mails, false);
        emailsSent += mails.size();
    }
}