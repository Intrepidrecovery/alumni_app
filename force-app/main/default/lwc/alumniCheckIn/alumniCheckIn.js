import { LightningElement } from "lwc";
import submitCheckIn from "@salesforce/apex/AlumniAppController.submitCheckIn";
import {
  getToken,
  clearSession,
  sitePath,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE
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

/** Daily check-in: mood, cravings, optional note, follow-up request, then confirmation. */
export default class AlumniCheckIn extends LightningElement {
  mood = null;
  cravings = null;
  note = "";
  wantsFollowUp = false;
  submitting = false;
  submitted = false;
  showSupport = false;
  error = "";
  noSession = false;
  expiredMessage = LINK_EXPIRED_MESSAGE;
  noteMax = NOTE_MAX;
  needsFocus = false;

  connectedCallback() {
    this.noSession = !getToken();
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
    return this.submitting ? "Submitting…" : "Submit check-in";
  }

  get homeHref() {
    return sitePath("/home");
  }

  get resultTitle() {
    return this.error
      ? "We couldn't save your check-in"
      : "Thanks for checking in";
  }

  get savedOk() {
    return !this.error;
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

  async handleSubmit(event) {
    if (event) {
      event.preventDefault();
    }
    if (this.submitDisabled) {
      return;
    }
    this.submitting = true;
    this.error = "";
    let result;
    try {
      result = await submitCheckIn({
        sessionToken: getToken(),
        mood: this.mood,
        cravings: this.cravings,
        note: this.note,
        wantsFollowUp: this.wantsFollowUp
      });
    } catch {
      this.submitting = false;
      this.error = TRY_AGAIN_MESSAGE;
      // Crisis information must not depend on the server answering.
      this.showSupport =
        this.mood === "Struggling" ||
        this.mood === "Need support" ||
        this.cravings === "High";
      if (this.showSupport) {
        this.finish();
      }
      return;
    }
    this.submitting = false;
    this.showSupport = !!(result && result.showSupport);
    if (!result || result.ok !== true) {
      if (result && result.error === "UNAVAILABLE") {
        clearSession();
        this.error = LINK_EXPIRED_MESSAGE;
      } else {
        this.error = TRY_AGAIN_MESSAGE;
      }
      if (!this.showSupport) {
        return;
      }
    }
    this.finish();
  }

  finish() {
    this.submitted = true;
    this.needsFocus = true;
  }
}
