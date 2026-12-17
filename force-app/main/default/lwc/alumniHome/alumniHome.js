import { LightningElement } from "lwc";
import getHome from "@salesforce/apex/AlumniAppController.getHome";
import updateSobrietyDate from "@salesforce/apex/AlumniAppController.updateSobrietyDate";
import {
  getToken,
  clearSession,
  isVerified,
  navigate,
  sitePath,
  isSessionInvalid,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE
} from "c/alumniSession";

const RING_RADIUS = 52;
const RING_CIRCUMFERENCE = 2 * Math.PI * RING_RADIUS;

const TILES = [
  { key: "recovery", label: "My recovery", enabled: false },
  { key: "checkin", label: "Check-in", enabled: true, path: "/check-in" },
  { key: "events", label: "Alumni events", enabled: false },
  { key: "resources", label: "Resources", enabled: false },
  { key: "support", label: "My support", enabled: false }
];

function todayIso() {
  const d = new Date();
  const pad = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

function plural(n, word) {
  return `${n} ${word}${n === 1 ? "" : "s"}`;
}

/**
 * Home screen. getHome slides the session expiry, so it is called imperatively (never @wire or
 * cacheable). SESSION_INVALID means the session is gone: clear it and show the neutral message.
 * Any other failure (UNAVAILABLE, network) keeps the session and offers a retry.
 */
export default class AlumniHome extends LightningElement {
  state = "loading"; // loading | ready | expired | error | signedOut
  data = {};
  message = "";
  editingDate = false;
  dateValue = "";
  dateError = "";
  savingDate = false;
  maxDate = todayIso();

  connectedCallback() {
    this.load();
  }

  async load() {
    const sessionToken = getToken();
    if (!sessionToken) {
      this.expire();
      return;
    }
    if (!isVerified()) {
      // Unverified session (for example Back from /verify): finish the identity check rather
      // than call getHome, which would fail and lose the single-use link's session.
      navigate("/verify");
      return;
    }
    this.state = "loading";
    let result;
    try {
      result = await getHome({ sessionToken });
    } catch {
      this.state = "error";
      this.message = TRY_AGAIN_MESSAGE;
      return;
    }
    if (!result || result.ok !== true) {
      if (isSessionInvalid(result)) {
        clearSession();
        this.expire();
        return;
      }
      this.state = "error";
      this.message = TRY_AGAIN_MESSAGE;
      return;
    }
    if (result.needsFirstRun === true) {
      navigate("/welcome");
      return;
    }
    this.data = result;
    this.state = "ready";
  }

  expire() {
    this.state = "expired";
    this.message = LINK_EXPIRED_MESSAGE;
  }

  get isLoading() {
    return this.state === "loading";
  }
  get isReady() {
    return this.state === "ready";
  }
  get isSignedOut() {
    return this.state === "signedOut";
  }
  get showMessage() {
    return this.state === "expired" || this.state === "error";
  }
  get canRetry() {
    return this.state === "error";
  }

  get greeting() {
    return this.data.firstName
      ? `Welcome back, ${this.data.firstName}`
      : "Welcome back";
  }

  get hasDays() {
    return this.data.daysSober !== null && this.data.daysSober !== undefined;
  }
  get daysSober() {
    return this.data.daysSober;
  }
  get daysWord() {
    return this.data.daysSober === 1 ? "day" : "days";
  }
  get hasMilestone() {
    return (
      this.data.daysToNextMilestone !== null &&
      this.data.daysToNextMilestone !== undefined &&
      !!this.data.nextMilestoneLabel
    );
  }
  get milestoneText() {
    return `${plural(this.data.daysToNextMilestone, "day")} until your ${
      this.data.nextMilestoneLabel
    } milestone`;
  }
  get ringLabel() {
    let label = `${plural(this.data.daysSober, "day")} in recovery`;
    if (this.hasMilestone) {
      label += `. ${this.milestoneText}`;
    }
    return label;
  }
  get ringCircumference() {
    return RING_CIRCUMFERENCE.toFixed(2);
  }
  get ringOffset() {
    const days = this.data.daysSober || 0;
    const toNext = this.data.daysToNextMilestone || 0;
    const progress = days + toNext > 0 ? days / (days + toNext) : 0;
    return (RING_CIRCUMFERENCE * (1 - progress)).toFixed(2);
  }

  get checkedInToday() {
    return this.data.checkedInToday === true;
  }
  /** Check-in KPI; null when getHome could not read it (the card is then left out). */
  get stats() {
    return this.data.stats || null;
  }
  get coordinatorName() {
    return this.data.coordinatorName;
  }

  get checkInHref() {
    return sitePath("/check-in");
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

  get tiles() {
    return TILES.map((t) => ({
      ...t,
      href: t.enabled ? sitePath(t.path) : null,
      className: "tile" + (t.enabled ? "" : " tile--disabled"),
      note: t.enabled ? "" : "Coming soon"
    }));
  }

  handleAddDate() {
    this.editingDate = true;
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
      this.dateError = "Please choose a date that isn't in the future.";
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
      this.data = {};
      this.editingDate = false;
      this.expire();
      return;
    }
    if (!result || result.ok !== true) {
      this.dateError =
        "We couldn't save that date. Please check it and try again.";
      return;
    }
    this.editingDate = false;
    this.dateValue = "";
    await this.load();
  }

  handleRetry() {
    this.load();
  }

  handleSignOut() {
    clearSession();
    this.data = {};
    this.state = "signedOut";
  }
}
