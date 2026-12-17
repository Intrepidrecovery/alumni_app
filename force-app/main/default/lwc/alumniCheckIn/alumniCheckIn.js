import { LightningElement } from "lwc";
import submitCheckIn from "@salesforce/apex/AlumniAppController.submitCheckIn";
import {
  getToken,
  clearSession,
  isVerified,
  isSessionInvalid,
  navigate,
  sitePath,
  LINK_EXPIRED_MESSAGE
} from "c/alumniSession";

// value = what Apex stores; label = what the alumnus reads.
const MOODS = [
  { value: "Great", label: "Great", face: "😄" },
  { value: "Good", label: "Good", face: "🙂" },
  { value: "Okay", label: "Okay", face: "😐" },
  { value: "Struggling", label: "Struggling", face: "😟" },
  { value: "Need support", label: "I need support", face: "😢" }
];
const CRAVINGS = ["None", "Mild", "Moderate", "High"];
const NOTE_MAX = 2000;
// Says plainly that nothing reached the coordinator. Used for UNAVAILABLE (temporary failure)
// and network errors; the server returns SESSION_INVALID when the link itself has expired.
const SAVE_FAILED_MESSAGE =
  "We couldn't save your check-in, so your coordinator hasn't seen it yet. Please try again. If it keeps failing, your link may have expired; ask your coordinator for a new one. Need help now? Call or text 988.";
const SESSION_EXPIRED_SAVE_MESSAGE =
  "We couldn't save your check-in, so your coordinator hasn't seen it yet. Your link has expired. Please ask your coordinator for a new one. Need help now? Call or text 988.";

/** Daily check-in: mood, cravings, optional note, follow-up request, then confirmation. */
export default class AlumniCheckIn extends LightningElement {
  mood = null;
  cravings = null;
  note = "";
  wantsFollowUp = false;
  submitting = false;
  submitted = false;
  failed = false;
  showSupport = false;
  stats = null;
  recovery = null;
  error = "";
  noSession = false;
  expiredMessage = LINK_EXPIRED_MESSAGE;
  noteMax = NOTE_MAX;
  needsFocus = false;

  connectedCallback() {
    this.noSession = !getToken();
    if (!this.noSession && !isVerified()) {
      // Unverified session (for example Back from /verify): finish the identity check first.
      navigate("/verify");
    }
  }

  renderedCallback() {
    if (this.needsFocus) {
      this.needsFocus = false;
      const heading = this.template.querySelector('[data-id="result-title"]');
      if (heading) {
        heading.focus();
      }
    }
  }

  /** Check-in KPI card: only after a saved check-in that came back with stats. */
  get showStats() {
    return this.submitted && !!this.stats;
  }

  /** Recovery card: only after a saved check-in that came back with days in recovery. */
  get showRecovery() {
    return this.submitted && !!this.recovery;
  }

  get showStatCards() {
    return this.showStats || this.showRecovery;
  }

  /** Side by side when both cards show; one card takes the full width. */
  get statsClass() {
    return (
      "ir-stats" +
      (this.showStats && this.showRecovery ? "" : " ir-stats--single")
    );
  }

  get showForm() {
    return !this.noSession && !this.submitted;
  }

  get moodOptions() {
    return MOODS.map((m) => {
      const selected = m.value === this.mood;
      return {
        ...m,
        id: `mood-${m.value.replace(/\s+/g, "-").toLowerCase()}`,
        checked: selected,
        className: "mood" + (selected ? " mood--selected" : "")
      };
    });
  }

  get cravingOptions() {
    return CRAVINGS.map((c) => {
      const selected = c === this.cravings;
      return {
        value: c,
        label: c,
        id: `cravings-${c.toLowerCase()}`,
        checked: selected,
        className: "segment" + (selected ? " segment--selected" : "")
      };
    });
  }

  get counterText() {
    return `${this.note.length.toLocaleString("en-US")} of 2,000 characters`;
  }

  get submitDisabled() {
    return this.submitting || !this.mood || !this.cravings;
  }

  get submitLabel() {
    if (this.submitting) {
      return "Submitting…";
    }
    return this.failed ? "Try again" : "Submit check-in";
  }

  get homeHref() {
    return sitePath("/home");
  }

  handleMood(event) {
    this.mood = event.target.value;
  }

  handleCravings(event) {
    this.cravings = event.target.value;
  }

  handleNote(event) {
    // Plain text only: rendered as text by the template, never as HTML.
    this.note = (event.target.value || "").slice(0, NOTE_MAX);
  }

  handleFollowUp(event) {
    this.wantsFollowUp = event.target.checked;
  }

  /** Client-side copy of the server rule, so crisis information never depends on the server. */
  get answersNeedSupport() {
    return (
      this.mood === "Struggling" ||
      this.mood === "Need support" ||
      this.cravings === "High"
    );
  }

  async handleSubmit(event) {
    if (event) {
      event.preventDefault();
    }
    if (this.submitDisabled) {
      return;
    }
    this.submitting = true;
    this.error = "";
    let result = null;
    try {
      result = await submitCheckIn({
        sessionToken: getToken(),
        mood: this.mood,
        cravings: this.cravings,
        note: this.note,
        wantsFollowUp: this.wantsFollowUp
      });
    } catch {
      result = null;
    }
    this.submitting = false;
    this.showSupport =
      !!(result && result.showSupport) || this.answersNeedSupport;
    if (!result || result.ok !== true) {
      // Keep the form and every answer so the same check-in can be sent again.
      this.failed = true;
      if (isSessionInvalid(result)) {
        clearSession();
        this.error = SESSION_EXPIRED_SAVE_MESSAGE;
      } else {
        this.error = SAVE_FAILED_MESSAGE;
      }
      return;
    }
    this.failed = false;
    this.stats = result.stats || null;
    this.recovery =
      result.daysSober !== null && result.daysSober !== undefined
        ? {
            daysSober: result.daysSober,
            daysToNextMilestone: result.daysToNextMilestone,
            nextMilestoneLabel: result.nextMilestoneLabel
          }
        : null;
    this.finish();
  }

  finish() {
    this.submitted = true;
    this.needsFocus = true;
  }
}
