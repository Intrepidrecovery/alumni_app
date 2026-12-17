import { LightningElement } from "lwc";
import getEvents from "@salesforce/apex/AlumniAppController.getEvents";
import {
  getToken,
  clearSession,
  isVerified,
  navigate,
  isSessionInvalid,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE
} from "c/alumniSession";

/** Filter chips in this order, labelled in the plural where it reads better. */
const CATEGORIES = [
  { value: "Meeting", label: "Meetings" },
  { value: "Social", label: "Social" },
  { value: "Workshop", label: "Workshops" },
  { value: "Other", label: "Other" }
];

function toDate(value) {
  const d = value ? new Date(value) : null;
  return d && !Number.isNaN(d.getTime()) ? d : null;
}

function timeOf(d, withZone) {
  return d.toLocaleTimeString(undefined, {
    hour: "numeric",
    minute: "2-digit",
    ...(withZone ? { timeZoneName: "short" } : {})
  });
}

/** Defence in depth: the server already sends https links only. */
function safeLink(link) {
  return typeof link === "string" && /^https:\/\/\S+$/i.test(link.trim())
    ? link.trim()
    : null;
}

/**
 * Alumni events: published upcoming events from getEvents (session token only), with filter
 * chips, a date block per card, the time in the alumnus's own locale and time zone (labelled
 * with the zone abbreviation) and an inline Details section. Text is rendered as text only.
 */
export default class AlumniEvents extends LightningElement {
  state = "loading"; // loading | ready | expired | error
  events = [];
  message = "";
  filter = "All";
  expanded = {};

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
      navigate("/verify");
      return;
    }
    this.state = "loading";
    let result;
    try {
      result = await getEvents({ sessionToken });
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
    this.events = Array.isArray(result.events) ? result.events : [];
    this.filter = "All";
    this.expanded = {};
    this.state = "ready";
  }

  expire() {
    this.events = [];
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
  get hasEvents() {
    return this.events.length > 0;
  }

  get chips() {
    const present = new Set(this.events.map((e) => e.category || "Other"));
    const list = [{ value: "All", label: "All" }].concat(
      CATEGORIES.filter((c) => present.has(c.value))
    );
    return list.map((c) => ({
      ...c,
      pressed: String(this.filter === c.value),
      className: "chip" + (this.filter === c.value ? " chip--on" : "")
    }));
  }

  get visibleEvents() {
    return this.events
      .filter(
        (e) => this.filter === "All" || (e.category || "Other") === this.filter
      )
      .map((e, index) => this.card(e, index));
  }

  get countText() {
    const n = this.visibleEvents.length;
    return `Showing ${n} event${n === 1 ? "" : "s"}`;
  }

  card(e, index) {
    const key = e.key || `event-${index}`;
    const start = toDate(e.startAt);
    const end = toDate(e.endAt);
    const sameDay = start && end && start.toDateString() === end.toDateString();
    let time = "";
    if (start) {
      time = sameDay
        ? `${timeOf(start, false)} – ${timeOf(end, true)}`
        : timeOf(start, true);
    }
    const weekday = start
      ? start.toLocaleDateString(undefined, { weekday: "long" })
      : "";
    const details = e.description || null;
    const link = safeLink(e.link);
    const open = this.expanded[key] === true;
    return {
      key,
      title: e.title,
      month: start
        ? start.toLocaleDateString(undefined, { month: "short" }).toUpperCase()
        : "",
      day: start ? String(start.getDate()) : "",
      when: start
        ? start.toLocaleDateString(undefined, {
            weekday: "long",
            month: "long",
            day: "numeric"
          })
        : "",
      weekday,
      metaRest: [time, e.location].filter((x) => !!x).join(" · "),
      hasDetails: !!(details || link),
      description: details,
      link,
      open,
      expandedText: String(open),
      detailsId: `details-${key}`,
      toggleLabel: open ? "Hide details" : "Details"
    };
  }

  handleFilter(event) {
    this.filter = event.currentTarget.dataset.value;
  }

  handleToggle(event) {
    const key = event.currentTarget.dataset.key;
    this.expanded = { ...this.expanded, [key]: !this.expanded[key] };
  }

  handleRetry() {
    this.load();
  }
}
