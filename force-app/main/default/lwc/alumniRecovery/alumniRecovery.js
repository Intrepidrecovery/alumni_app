import { LightningElement } from "lwc";
import getRecovery from "@salesforce/apex/AlumniAppController.getRecovery";
import updateSobrietyDate from "@salesforce/apex/AlumniAppController.updateSobrietyDate";
import {
  getToken,
  clearSession,
  isVerified,
  navigate,
  isSessionInvalid,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE,
  DATE_FUTURE_MESSAGE,
  DATE_SAVE_FAILED_MESSAGE,
  todayIso
} from "c/alumniSession";

const RADIUS = 52;
const CIRCUMFERENCE = 2 * Math.PI * RADIUS;

function plural(n, word) {
  return `${n} ${word}${n === 1 ? "" : "s"}`;
}

/** Calendar date (YYYY-MM-DD) read as a local date, so it never shifts by a time zone. */
function parseIsoDate(iso) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || "");
  return m ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3])) : null;
}

/** "90-day" reads "90 day", "6 months" reads "6 month", "1 year" stays, before "mark". */
function milestoneNoun(label) {
  const text = String(label || "");
  const unit = /^(\d+)[ -](day|month|year)s?$/.exec(text);
  return unit ? `${unit[1]} ${unit[2]}` : text;
}

/**
 * "My recovery": days in recovery (128px ring beside the next-mark line), the 30/60/90-day,
 * 6-month and 1-year milestones as a compact checklist, the last 30 days of check-ins as dots
 * (dates only) and the sobriety date as a list row with "Change" (opens the inline date form).
 * Data comes from getRecovery (session token only). The date form follows Home's rules: no
 * future dates, the plain save-failed message, and an expired session ends the page.
 */
export default class AlumniRecovery extends LightningElement {
  state = "loading"; // loading | ready | expired | error
  data = {};
  message = "";
  editingDate = false;
  dateValue = "";
  dateError = "";
  savingDate = false;
  maxDate = todayIso();

  focusDateTitle = false;

  connectedCallback() {
    this.load();
  }

  renderedCallback() {
    if (this.focusDateTitle) {
      this.focusDateTitle = false;
      const title = this.template.querySelector('[data-id="date-title"]');
      if (title) {
        title.focus();
      }
    }
  }

  /**
   * Loads the page. quiet (after saving the date) keeps the current page on screen instead of
   * switching to "Loading…", so the date card and keyboard focus stay where they were.
   */
  async load(quiet = false) {
    const sessionToken = getToken();
    if (!sessionToken) {
      this.expire();
      return;
    }
    if (!isVerified()) {
      navigate("/verify");
      return;
    }
    if (!quiet) {
      this.state = "loading";
    }
    let result;
    try {
      result = await getRecovery({ sessionToken });
    } catch {
      this.fail();
      return;
    }
    if (!result || result.ok !== true) {
      if (isSessionInvalid(result)) {
        clearSession();
        this.expire();
        return;
      }
      this.fail();
      return;
    }
    this.data = result;
    this.state = "ready";
  }

  expire() {
    this.data = {};
    this.editingDate = false;
    this.state = "expired";
    this.message = LINK_EXPIRED_MESSAGE;
  }

  fail() {
    this.state = "error";
    this.message = TRY_AGAIN_MESSAGE;
  }

  get isLoading() {
    return this.state === "loading";
  }
  get isReady() {
    return this.state === "ready";
  }
  get showMessage() {
    return this.state === "expired" || this.state === "error";
  }
  get canRetry() {
    return this.state === "error";
  }

  get hasDays() {
    return this.data.daysSober !== null && this.data.daysSober !== undefined;
  }
  get days() {
    return Math.max(0, Number(this.data.daysSober) || 0);
  }
  get unitText() {
    return this.days === 1 ? "day" : "days";
  }
  get hasNext() {
    return (
      this.data.daysToNextMilestone !== null &&
      this.data.daysToNextMilestone !== undefined &&
      !!this.data.nextMilestoneLabel
    );
  }
  get toNext() {
    return Math.max(0, Number(this.data.daysToNextMilestone) || 0);
  }
  /** "80 days until your 6 month mark." */
  get nextMilestoneText() {
    return `${plural(this.toNext, "day")} until your ${milestoneNoun(
      this.data.nextMilestoneLabel
    )} mark.`;
  }
  get ringLabel() {
    let label = `${plural(this.days, "day")} in recovery.`;
    if (this.hasNext) {
      label += ` ${this.nextMilestoneText}`;
    }
    return label;
  }
  get progress() {
    const total = this.days + (this.hasNext ? this.toNext : 0);
    return total > 0 ? Math.min(this.days / total, 1) : 0;
  }
  get circumference() {
    return CIRCUMFERENCE.toFixed(2);
  }
  get offset() {
    return (CIRCUMFERENCE * (1 - this.progress)).toFixed(2);
  }
  get fillClass() {
    return "ring__fill" + (this.progress === 0 ? " ring__fill--empty" : "");
  }

  /** Milestones with a marker: reached (tick), next (the first not reached) or future. */
  get milestones() {
    const list = Array.isArray(this.data.milestones)
      ? this.data.milestones
      : [];
    let nextFound = false;
    return list.map((m, index) => {
      let stateName = "future";
      if (m.reached) {
        stateName = "reached";
      } else if (!nextFound) {
        stateName = "next";
        nextFound = true;
      }
      const away = Math.max(0, Number(m.daysAway) || 0);
      return {
        key: `m-${m.days}`,
        label: m.label,
        state: stateName,
        isNext: stateName === "next",
        marker: m.reached ? "✓" : String(index + 1),
        dotClass:
          "ms__dot" +
          (m.reached ? " ms__dot--done" : "") +
          (stateName === "next" ? " ms__dot--next" : ""),
        status: m.reached ? "Done" : `In ${plural(away, "day")}`
      };
    });
  }

  get checkInDays() {
    return Array.isArray(this.data.checkInDays) ? this.data.checkInDays : [];
  }
  get dots() {
    const list = this.checkInDays;
    return list.map((d, i) => ({
      key: `d-${d.day || i}`,
      className:
        "dot" +
        (d.checkedIn ? " dot--done" : "") +
        (i === list.length - 1 ? " dot--today" : "")
    }));
  }
  get checkedCount() {
    return this.checkInDays.filter((d) => d.checkedIn).length;
  }
  get windowDays() {
    return this.checkInDays.length || 30;
  }
  get checkedToday() {
    const list = this.checkInDays;
    return list.length > 0 && list[list.length - 1].checkedIn === true;
  }
  get dotsLabel() {
    return (
      `You checked in on ${this.checkedCount} of the last ${this.windowDays} days. ` +
      (this.checkedToday
        ? "You have checked in today."
        : "You haven't checked in yet today.")
    );
  }
  get dotsCaption() {
    return `You checked in ${this.checkedCount} of ${this.windowDays} days.`;
  }

  get sobrietyDateText() {
    const d = parseIsoDate(this.data.sobrietyDate);
    return d
      ? d.toLocaleDateString("en-US", {
          month: "long",
          day: "numeric",
          year: "numeric"
        })
      : "";
  }

  /** The date form shows in the empty state, or after "Change date". */
  get showDateForm() {
    return !this.hasDays || this.editingDate;
  }
  get showChangeButton() {
    return this.hasDays && !this.editingDate;
  }
  /** "date-card" (a list row) with a date; "empty" (the friendly add-date card) without one. */
  get dateCardId() {
    return this.hasDays ? "date-card" : "empty";
  }
  get dateBoxClass() {
    return this.hasDays ? "ir-list date-box" : "ir-card date-box";
  }
  get dateHeadClass() {
    return this.hasDays ? "ir-row" : "date-head";
  }
  get dateTitle() {
    return this.hasDays ? "Sobriety date" : "Add your sobriety date";
  }
  get dateTitleClass() {
    return "date-title " + (this.hasDays ? "ir-row__title" : "ir-card__title");
  }
  get canCancelDate() {
    return this.hasDays;
  }
  get dateInvalid() {
    return this.dateError ? "true" : null;
  }
  get dateDescribedBy() {
    return this.dateError ? "date-hint date-error" : "date-hint";
  }
  get dateSaveDisabled() {
    return this.savingDate || !this.dateValue;
  }
  get dateSaveLabel() {
    return this.savingDate ? "Saving…" : "Save date";
  }

  handleChangeDate() {
    this.editingDate = true;
    this.dateValue = /^\d{4}-\d{2}-\d{2}/.test(this.data.sobrietyDate || "")
      ? this.data.sobrietyDate.slice(0, 10)
      : "";
    this.dateError = "";
  }

  handleDateCancel(event) {
    if (event) {
      event.preventDefault();
    }
    this.editingDate = false;
    this.dateValue = "";
    this.dateError = "";
  }

  handleDateChange(event) {
    this.dateValue = event.target.value || "";
  }

  async handleDateSave(event) {
    if (event) {
      event.preventDefault();
    }
    if (this.dateSaveDisabled) {
      return;
    }
    if (this.dateValue > this.maxDate) {
      this.dateError = DATE_FUTURE_MESSAGE;
      return;
    }
    this.savingDate = true;
    this.dateError = "";
    let result = null;
    try {
      result = await updateSobrietyDate({
        sessionToken: getToken(),
        sobrietyDate: this.dateValue
      });
    } catch {
      result = null;
    }
    this.savingDate = false;
    if (isSessionInvalid(result)) {
      clearSession();
      this.expire();
      return;
    }
    if (!result || result.ok !== true) {
      this.dateError = DATE_SAVE_FAILED_MESSAGE;
      return;
    }
    this.editingDate = false;
    this.dateValue = "";
    // The form (and the focused Save button) goes away: put focus on the date card's heading.
    this.focusDateTitle = true;
    await this.load(true);
  }

  handleRetry() {
    this.load();
  }
}
