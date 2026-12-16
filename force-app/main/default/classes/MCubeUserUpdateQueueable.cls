/****************************************************************
* Class Name   : MCubeUserUpdateQueueable
* Company      : Fingertipplus
* Created Date : 09-12-2026
* Modified Date: 09-12-2026
* @author      : Srivalli
* Used By      : mcubeCallActivityController
* @description : Queueable Apex class used to asynchronously update
*                the Salesforce User's Active_MCube_Call_Details_ID__c
*                field with the MCube Call ID when a Connecting event
*                is received from the MCube telephony webhook.
*                It receives the Salesforce User ID and MCube Call ID
*                from the controller and updates the corresponding
*                User record in a separate transaction.
* -----------------------------------------------------------------------------
* Ver | Author   | Date       | Description
* -----------------------------------------------------------------------------
* 1.0 | Tharun   | 29-06-2026 | Initial version
* 1.1 | Srivalli | 09-12-2026 | Added MCube Call ID update to the
*                              Salesforce User asynchronously.
* -----------------------------------------------------------------------------
****************************************************************/

public class MCubeUserUpdateQueueable implements Queueable {

    // Salesforce User record ID.
    private Id userId;

    // MCube Call ID (Call_Id__c).
    private String mcubeCallId;


    /************************************************************
     * Constructor
     *
     * Receives the User ID and MCube Call ID.
     ************************************************************/
    public MCubeUserUpdateQueueable(
        Id userId,
        String mcubeCallId
    ) {
        this.userId = userId;
        this.mcubeCallId = mcubeCallId;
    }


    /************************************************************
     * Execute Method
     *
     * Updates the User's Active_MCube_Call_Details_ID__c field
     * with the actual MCube Call ID.
     ************************************************************/
    public void execute(QueueableContext context) {

        // Validate values before updating.
        if (userId == null || String.isBlank(mcubeCallId)) {
            return;
        }

        // Create a User record for updating.
        User userRecord = new User(
            Id = userId,

            // Store the MCube Call ID as Text.
            Active_MCube_Call_Details_ID__c = mcubeCallId
        );

        // Update the User record.
        update userRecord;
    }
}