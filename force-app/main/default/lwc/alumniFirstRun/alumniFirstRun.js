import { LightningElement } from "lwc";
import completeFirstRun from "@salesforce/apex/AlumniAppController.completeFirstRun";
import {
  getToken,
  setNeedsFirstRun,
  navigate,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE
} from "c/alumniSession";

const REMINDERS = [
  { value: "Text", label: "Text message" },
  { value: "Email", label: "Email" },
  { value: "None", label: "No reminders" }
];

function todayIso() {
  const d = new Date();
  const pad = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

/** First-run: plain-language consent, optional sobriety date and reminder preference. */
export default class AlumniFirstRun extends LightningElement {
  consent = false;
  sobrietyDate = "";
  reminderPref = "None";
  error = "";
  submitting = false;
  noSession = false;
  expiredMessage = LINK_EXPIRED_MESSAGE;
  maxDate = todayIso();
  focusDone = false;

  connectedCallback() {
    this.noSession = !getToken();
  }

  renderedCallback() {
    if (this.focusDone || this.noSession) {
      return;
    }
    this.focusDone = true;
    let focus = null;
    try {
      focus = new URLSearchParams(window.location.search).get("focus");
    } catch {
      focus = null;
    }
    if (focus === "date") {
      const input = this.template.querySelector('[data-id="sobriety-date"]');
      if (input) {
        input.focus();
      }
    }
  }

  get reminderOptions() {
    return REMINDERS.map((r) => ({
      ...r,
      id: `reminder-${r.value}`,
      checked: r.value === this.reminderPref
    }));
  }

  get submitDisabled() {
    return this.submitting || !this.consent;
  }

  get dateInvalid() {
    return this.error ? "true" : null;
  }

  get dateDescribedBy() {
    return this.error ? "sobriety-hint first-run-error" : "sobriety-hint";
  }

  get submitLabel() {
    return this.submitting ? "Saving…" : "Continue";
  }

  handleConsent(event) {
    this.consent = event.target.checked;
  }

  handleDate(event) {
    this.sobrietyDate = event.target.value || "";
  }

  handleReminder(event) {
    this.reminderPref = event.target.value;
  }

  async handleSubmit(event) {
    if (event) {
      event.preventDefault();
    }
    if (this.submitDisabled) {
      return;
    }
    if (this.sobrietyDate && this.sobrietyDate > this.maxDate) {
      this.error = "Please choose a date that isn't in the future.";
      return;
    }
    this.submitting = true;
    this.error = "";
    let ok = false;
    try {
      ok = await completeFirstRun({
        sessionToken: getToken(),
        sobrietyDate: this.sobrietyDate || null,
        consent: this.consent === true,
        reminderPref: this.reminderPref
      });
    } catch {
      this.submitting = false;
      this.error = TRY_AGAIN_MESSAGE;
      return;
    }
    this.submitting = false;
    if (ok === true) {
      setNeedsFirstRun(false);
      navigate("/home");
      return;
    }
    this.error =
      "We couldn't save that. Please check your answers and try again.";
  }
}
