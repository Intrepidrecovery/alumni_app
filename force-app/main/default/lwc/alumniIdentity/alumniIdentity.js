import { LightningElement } from "lwc";
import confirmIdentity from "@salesforce/apex/AlumniAppController.confirmIdentity";
import {
  getToken,
  clearSession,
  isSessionInvalid,
  needsFirstRun,
  setVerified,
  navigate,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE
} from "c/alumniSession";

const MONTHS = [
  "January",
  "February",
  "March",
  "April",
  "May",
  "June",
  "July",
  "August",
  "September",
  "October",
  "November",
  "December"
];
const MAX_ATTEMPTS = 5;
const FAILED = "We couldn't confirm that. Please check the date and try again.";
const LOCKED = "We couldn't confirm that. Please contact your coordinator.";

/** Asks for date of birth before any personal data is shown. Failure text never gives hints. */
export default class AlumniIdentity extends LightningElement {
  month = "";
  day = "";
  year = "";
  error = "";
  submitting = false;
  attempts = 0;
  noSession = false;
  expiredMessage = LINK_EXPIRED_MESSAGE;

  connectedCallback() {
    this.noSession = !getToken();
  }

  get monthOptions() {
    return MONTHS.map((label, i) => ({
      value: String(i + 1),
      label,
      selected: String(i + 1) === this.month
    }));
  }

  get isoDate() {
    const m = parseInt(this.month, 10);
    const d = /^\d{1,2}$/.test(this.day) ? parseInt(this.day, 10) : NaN;
    const y = /^\d{4}$/.test(this.year) ? parseInt(this.year, 10) : NaN;
    if (!m || !d || !y) {
      return null;
    }
    const now = new Date();
    if (y < 1900 || y > now.getFullYear()) {
      return null;
    }
    const date = new Date(Date.UTC(y, m - 1, d));
    if (date.getUTCMonth() !== m - 1 || date.getUTCDate() !== d) {
      return null; // e.g. 31 April
    }
    const pad = (n) => String(n).padStart(2, "0");
    return `${y}-${pad(m)}-${pad(d)}`;
  }

  get locked() {
    return this.attempts >= MAX_ATTEMPTS;
  }

  get submitDisabled() {
    return this.submitting || this.locked || !this.isoDate;
  }

  get ariaInvalid() {
    return this.error ? "true" : null;
  }

  get describedBy() {
    return this.error ? "dob-error" : null;
  }

  get submitLabel() {
    return this.submitting ? "Checking…" : "Continue";
  }

  handleField(event) {
    const field = event.target.dataset.id;
    this[field] = (event.target.value || "").trim();
  }

  async handleSubmit(event) {
    if (event) {
      event.preventDefault();
    }
    const dob = this.isoDate;
    if (!dob || this.submitDisabled) {
      return;
    }
    this.submitting = true;
    this.error = "";
    let result = null;
    try {
      result = await confirmIdentity({ sessionToken: getToken(), dob });
    } catch {
      this.submitting = false;
      this.error = TRY_AGAIN_MESSAGE;
      return;
    }
    this.submitting = false;
    if (result && result.ok === true) {
      setVerified(true);
      navigate(needsFirstRun() ? "/welcome" : "/home");
      return;
    }
    if (isSessionInvalid(result)) {
      // The session (not the date) is the problem: show the expired-link message.
      clearSession();
      this.noSession = true;
      return;
    }
    if (!result || result.error !== "NOT_CONFIRMED") {
      // Temporary failure: not counted as an attempt.
      this.error = TRY_AGAIN_MESSAGE;
      return;
    }
    this.attempts += 1;
    this.error = this.locked ? LOCKED : FAILED;
  }
}
