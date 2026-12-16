import { LightningElement } from "lwc";
import getHome from "@salesforce/apex/AlumniAppController.getHome";
import {
  getToken,
  clearSession,
  navigate,
  sitePath,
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

function plural(n, word) {
  return `${n} ${word}${n === 1 ? "" : "s"}`;
}

/**
 * Home screen. getHome slides the session expiry, so it is called imperatively (never @wire or
 * cacheable). ok:false means the session is gone: clear it and show the neutral message.
 */
export default class AlumniHome extends LightningElement {
  state = "loading"; // loading | ready | expired | error | signedOut
  data = {};
  message = "";

  connectedCallback() {
    this.load();
  }

  async load() {
    const sessionToken = getToken();
    if (!sessionToken) {
      this.expire();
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
      clearSession();
      this.expire();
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
  get coordinatorName() {
    return this.data.coordinatorName;
  }

  get checkInHref() {
    return sitePath("/check-in");
  }
  get addDateHref() {
    return sitePath("/welcome?focus=date");
  }

  get tiles() {
    return TILES.map((t) => ({
      ...t,
      href: t.enabled ? sitePath(t.path) : null,
      className: "tile" + (t.enabled ? "" : " tile--disabled"),
      note: t.enabled ? "" : "Coming soon"
    }));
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
