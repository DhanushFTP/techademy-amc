/****************************************************************
* Component    : mcubeCallActivity
* Company      : Fingertipplus
* Created Date : 09-12-2026
* @author      : Srivalli
* @description : Shows the current or latest MCube call and a
*                filterable, sortable, paginated call history.
*                Apex: MCubeCallActivityService
****************************************************************/
import { LightningElement } from 'lwc';
import getRecentCall from '@salesforce/apex/MCubeCallActivityService.getRecentCall';
import getCallHistory from '@salesforce/apex/MCubeCallActivityService.getCallHistory';
import USER_LOCALE from '@salesforce/i18n/locale';
import USER_TIME_ZONE from '@salesforce/i18n/timeZone';

const PERIODS = [
    { label: 'Last 1 Hour', value: 'Last 1 Hour' },
    { label: 'Today', value: 'Today' },
    { label: 'Yesterday', value: 'Yesterday' }
];

// Values must match the keys of SORT_FIELD_MAP in the Apex class.
const SORT_FIELDS = [
    { label: 'Lead Name', value: 'LeadName' },
    { label: 'Call Type', value: 'CallType' },
    { label: 'Call Status', value: 'CallStatus' },
    { label: 'Date & Time', value: 'DateTime' },
    { label: 'Start Date', value: 'StartDate' }
];

const DATE_SORT_FIELDS = new Set(['DateTime', 'StartDate']);
const STATUS_VARIANTS = { 'in progress': 'live', completed: 'done', missed: 'missed' };

const ASC = 'ASC';
const DESC = 'DESC';
const DEFAULT_PERIOD = 'Today';
const DEFAULT_SORT = 'StartDate';
const DEFAULT_PAGE_SIZE = 3;
const EMPTY_VALUE = '—';
const UNKNOWN_LEAD = 'Unknown Lead';

const DATE_TIME_OPTIONS = {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    hour: 'numeric',
    minute: '2-digit'
};

function buildFormatter(options) {
    try {
        return new Intl.DateTimeFormat(USER_LOCALE, { ...options, timeZone: USER_TIME_ZONE });
    } catch (e) {
        // Fallback for an unsupported locale or time zone value
        return new Intl.DateTimeFormat(undefined, options);
    }
}

const dateTimeFormatter = buildFormatter(DATE_TIME_OPTIONS);
const refreshedFormatter = buildFormatter({ ...DATE_TIME_OPTIONS, timeZoneName: 'short' });

function formatDateTime(value) {
    if (!value) {
        return EMPTY_VALUE;
    }
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? EMPTY_VALUE : dateTimeFormatter.format(date);
}

function reduceErrors(error) {
    if (!error) {
        return 'Something went wrong. Please try again.';
    }
    if (Array.isArray(error.body)) {
        return error.body.map((item) => item.message).join(', ');
    }
    if (error.body && error.body.message) {
        return error.body.message;
    }
    if (error.message) {
        return error.message;
    }
    return 'Something went wrong. Please try again.';
}

function toViewModel(dto, source) {
    const callStatus = dto.callStatus || (dto.isActive ? 'In Progress' : EMPTY_VALUE);
    const variant = STATUS_VARIANTS[callStatus.toLowerCase()] || (dto.isActive ? 'live' : '');

    return {
        key: `${source}-${dto.callRecordId}`,
        recordId: dto.callRecordId,
        leadId: dto.leadId,
        leadName: dto.leadName || UNKNOWN_LEAD,
        leadMobile: dto.leadMobile || EMPTY_VALUE,
        leadStatus: dto.leadStatus || EMPTY_VALUE,
        callType: dto.callType || EMPTY_VALUE,
        callStatus,
        badgeClass: variant ? `badge ${variant}` : 'badge',
        dateTimeLabel: formatDateTime(dto.endTime),
        startDateTimeLabel: formatDateTime(dto.startTime)
    };
}

export default class McubeCallActivity extends LightningElement {
    // Call history state
    period = DEFAULT_PERIOD;
    sortBy = DEFAULT_SORT;
    sortDirection = DESC;
    pageNumber = 1;
    pageSize = DEFAULT_PAGE_SIZE;
    totalRecords = 0;
    totalPages = 0;
    calls = [];
    isHistoryLoading = false;
    historyError;
    lastRefreshed;

    // Recent call state
    recentCall;
    recentChecked = false;
    isRecentLoading = false;
    recentError;

    // Details modal state
    selectedCall;

    historyRequestId = 0;
    returnFocusTarget;
    focusDialogPending = false;

    connectedCallback() {
        this.loadHistory();
    }

    renderedCallback() {
        if (this.focusDialogPending) {
            const closeButton = this.template.querySelector('[data-id="close"]');
            if (closeButton) {
                closeButton.focus();
                this.focusDialogPending = false;
            }
        }
    }

    // ---------- Getters ----------

    get checkButtonLabel() {
        return this.isRecentLoading ? 'Checking…' : 'Check Latest Call';
    }

    get periodOptions() {
        return PERIODS.map((option) => ({ ...option, selected: option.value === this.period }));
    }

    get sortOptions() {
        return SORT_FIELDS.map((option) => ({ ...option, selected: option.value === this.sortBy }));
    }

    get directionIcon() {
        return this.sortDirection === ASC ? '↑' : '↓';
    }

    get directionLabel() {
        return this.sortDirection === ASC
            ? 'Ascending. Tap for descending.'
            : 'Descending. Tap for ascending.';
    }

    get hasCalls() {
        return this.calls.length > 0;
    }

    get callsClass() {
        return this.isHistoryLoading && this.hasCalls ? 'calls is-loading' : 'calls';
    }

    get ariaBusy() {
        return this.isHistoryLoading ? 'true' : 'false';
    }

    get refreshedLabel() {
        return this.lastRefreshed
            ? `Updated · ${refreshedFormatter.format(this.lastRefreshed)}`
            : 'Loading call history…';
    }

    get recordCountLabel() {
        if (!this.totalRecords) {
            return '0 calls';
        }
        const start = (this.pageNumber - 1) * this.pageSize + 1;
        const end = Math.min(this.pageNumber * this.pageSize, this.totalRecords);
        return `${start}–${end} of ${this.totalRecords} calls`;
    }

    get isPreviousDisabled() {
        return this.isHistoryLoading || this.pageNumber <= 1;
    }

    get isNextDisabled() {
        return this.isHistoryLoading || this.pageNumber >= this.totalPages;
    }

    // ---------- Data loading ----------

    async loadHistory() {
        const requestId = ++this.historyRequestId;
        this.isHistoryLoading = true;
        this.historyError = undefined;

        try {
            const response = await getCallHistory({
                dateFilter: this.period,
                sortBy: this.sortBy,
                sortDirection: this.sortDirection,
                pageNumber: this.pageNumber
            });

            // Ignore responses from superseded requests
            if (requestId !== this.historyRequestId) {
                return;
            }

            const totalPages = (response && response.totalPages) || 0;

            // Records were removed since the last load: move to the last page
            if (totalPages > 0 && this.pageNumber > totalPages) {
                this.pageNumber = totalPages;
                this.loadHistory();
                return;
            }

            this.pageSize = (response && response.pageSize) || DEFAULT_PAGE_SIZE;
            this.totalRecords = (response && response.totalRecords) || 0;
            this.totalPages = totalPages;
            this.calls = ((response && response.records) || []).map((dto) => toViewModel(dto, 'history'));
            this.lastRefreshed = new Date();
        } catch (error) {
            if (requestId !== this.historyRequestId) {
                return;
            }
            this.calls = [];
            this.totalRecords = 0;
            this.totalPages = 0;
            this.historyError = reduceErrors(error);
        } finally {
            if (requestId === this.historyRequestId) {
                this.isHistoryLoading = false;
            }
        }
    }

    async handleCheckLatestCall() {
        this.isRecentLoading = true;
        this.recentError = undefined;

        try {
            const result = await getRecentCall();
            this.recentCall = result ? toViewModel(result, 'recent') : undefined;
            this.recentChecked = true;
        } catch (error) {
            this.recentCall = undefined;
            this.recentError = reduceErrors(error);
        } finally {
            this.isRecentLoading = false;
        }
    }

    // ---------- Filter, sort and pager handlers ----------

    handlePeriodChange(event) {
        this.period = event.target.value;
        this.pageNumber = 1;
        this.loadHistory();
    }

    handleSortChange(event) {
        this.sortBy = event.target.value;
        this.sortDirection = DATE_SORT_FIELDS.has(this.sortBy) ? DESC : ASC;
        this.pageNumber = 1;
        this.loadHistory();
    }

    handleDirectionToggle() {
        this.sortDirection = this.sortDirection === ASC ? DESC : ASC;
        this.pageNumber = 1;
        this.loadHistory();
    }

    handlePrevious() {
        if (this.pageNumber > 1) {
            this.pageNumber -= 1;
            this.loadHistory();
        }
    }

    handleNext() {
        if (this.pageNumber < this.totalPages) {
            this.pageNumber += 1;
            this.loadHistory();
        }
    }

    // ---------- Details modal ----------

    handleLeadClick(event) {
        const key = event.currentTarget.dataset.key;
        const call =
            this.recentCall && this.recentCall.key === key
                ? this.recentCall
                : this.calls.find((item) => item.key === key);

        if (!call) {
            return;
        }

        this.returnFocusTarget = event.currentTarget;
        this.selectedCall = call;
        this.focusDialogPending = true;
    }

    closeDetails() {
        this.selectedCall = undefined;

        const target = this.returnFocusTarget;
        this.returnFocusTarget = undefined;

        if (target && target.isConnected) {
            // Wait for the modal to be removed before restoring focus
            Promise.resolve().then(() => target.focus());
        }
    }

    handleDialogKeydown(event) {
        if (event.key === 'Escape') {
            event.preventDefault();
            event.stopPropagation();
            this.closeDetails();
        } else if (event.key === 'Tab') {
            // Close is the only focusable element: keep focus inside the modal
            event.preventDefault();
            const closeButton = this.template.querySelector('[data-id="close"]');
            if (closeButton) {
                closeButton.focus();
            }
        }
    }
}