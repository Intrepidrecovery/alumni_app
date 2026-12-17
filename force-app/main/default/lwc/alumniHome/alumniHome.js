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
  TRY_AGAIN_MESSAGE,
  DATE_FUTURE_MESSAGE,
  DATE_SAVE_FAILED_MESSAGE,
  todayIso
} from "c/alumniSession";

const TILES = [
  { key: "recovery", label: "My recovery", enabled: true, path: "/recovery" },
  { key: "checkin", label: "Check-in", enabled: true, path: "/check-in" },
  { key: "events", label: "Alumni events", enabled: true, path: "/events" },
  { key: "resources", label: "Resources", enabled: true, path: "/resources" },
  { key: "support", label: "My support", enabled: true, path: "/support" }
];

/** "Thursday, December 17" for an ISO date (YYYY-MM-DD) read as a calendar date, else today. */
function readingDateLabel(iso) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || "");
  const d = m
    ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]))
    : new Date();
  return d.toLocaleDateString("en-US", {
    weekday: "long",
    month: "long",
    day: "numeric"
  });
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
  get checkedInToday() {
    return this.data.checkedInToday === true;
  }
  /** Floating "Check in" button: only until today's check-in is done (then not rendered). */
  get showCheckInButton() {
    return !this.checkedInToday;
  }
  get pageClass() {
    return "page" + (this.showCheckInButton ? " page--fab" : "");
  }
  /** Check-in KPI; null when getHome could not read it (the card is then left out). */
  get stats() {
    return this.data.stats || null;
  }
  /** Recovery and Check-ins side by side; one full-width column when only one card shows. */
  get statsClass() {
    return (
      "ir-stats" + (!this.stats || this.editingDate ? " ir-stats--single" : "")
    );
  }
  /** "Just for today": shown only when getHome returned a reading. */
  get hasReading() {
    return !!(this.data.readingTitle && this.data.readingBody);
  }
  get readingTitle() {
    return this.data.readingTitle;
  }
  get readingBody() {
    return this.data.readingBody;
  }
  get readingDateText() {
    return readingDateLabel(this.data.readingDate);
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
      this.data = {};
      this.editingDate = false;
      this.expire();
      return;
    }
    if (!result || result.ok !== true) {
      this.dateError = DATE_SAVE_FAILED_MESSAGE;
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
