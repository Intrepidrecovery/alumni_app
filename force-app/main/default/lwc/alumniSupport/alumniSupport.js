import { LightningElement } from "lwc";
import getSupport from "@salesforce/apex/AlumniAppController.getSupport";
import requestCallback from "@salesforce/apex/AlumniAppController.requestCallback";
import {
  getToken,
  clearSession,
  isVerified,
  navigate,
  isSessionInvalid,
  phoneDigits,
  BUSINESS_HOURS,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE
} from "c/alumniSession";

// value = what Apex accepts; label = what the alumnus reads.
const WHO = [
  { value: "Coordinator", label: "My coordinator" },
  { value: "Alumni team", label: "Alumni team" },
  { value: "Admissions", label: "Admissions" }
];
const TIMES = [
  { value: "Morning", label: "Morning" },
  { value: "Afternoon", label: "Afternoon" }
];
// Matches AlumniAppController.CALLBACK_NOTE_MAX (Task.App_Callback_Note__c is a Text Area 255).
const NOTE_MAX = 255;
// requestCallback error when no Task could be created (AlumniAppController.CALLBACK_NOT_SENT).
const NOT_SENT = "NOT_SENT";
const ICON_PHONE =
  "M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2z";
const ICON_TEXT = "M4 5h16v11H9l-5 4z";
// Failure copy says plainly that nothing was sent; every message ends with the 988 line.
const SEND_FAILED_MESSAGE =
  "Your request was not sent. Please try again. If it keeps failing, your link may have run out. Ask your coordinator for a new one. Need help now? Call or text 988.";
const SEND_EXPIRED_MESSAGE =
  "Your request was not sent because your link ran out. Please ask your coordinator for a new one. Need help now? Call or text 988.";
const NOT_SENT_MESSAGE =
  "Your request was not sent, so no one will call you yet. Please try again later. Need to talk now? Call or text 988.";
const SENT_MESSAGE =
  "Request sent. Someone will reach out during business hours. Need help sooner? Call or text 988.";
const ALREADY_MESSAGE =
  "We already have your request. Someone will reach out during business hours. Need help sooner? Call or text 988.";

function options(list, selected, name) {
  return list.map((o) => {
    const isOn = o.value === selected;
    return {
      ...o,
      id: `${name}-${o.value.replace(/\s+/g, "-").toLowerCase()}`,
      checked: isOn,
      className: "pill" + (isOn ? " pill--on" : "")
    };
  });
}

/**
 * Support: the alumnus's coordinator as a list row with business hours and Call / Text buttons
 * when a work phone is known; the admissions and alumni team direct lines (Alumni_App_Setting,
 * each row only when a number is set); an "Ask for a call back" form (requestCallback); and, last
 * and always (also while loading, on errors and when the link has run out), a quiet "In an
 * emergency" list (988 call or text, 911) with the "not monitored 24/7" notice. "Request sent" is shown only when
 * Apex says a Task was created (ok true). A failed send, including NOT_SENT (nobody could be
 * asked to call back), keeps every input and says plainly that nothing was sent; an expired
 * session says the link has expired.
 */
export default class AlumniSupport extends LightningElement {
  state = "loading"; // loading | ready | expired | error
  data = {};
  message = "";
  who = "Coordinator";
  bestTime = "Morning";
  note = "";
  sending = false;
  failed = false;
  sendError = "";
  sent = false;
  alreadyRequested = false;
  needsFocus = false;
  noteMax = NOTE_MAX;

  connectedCallback() {
    this.load();
  }

  renderedCallback() {
    if (this.needsFocus) {
      this.needsFocus = false;
      const heading = this.template.querySelector(
        '[data-id="confirmation-title"]'
      );
      if (heading) {
        heading.focus();
      }
    }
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
      result = await getSupport({ sessionToken });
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
    if (!result.coordinatorName) {
      this.who = "Alumni team";
    }
    this.state = "ready";
  }

  expire() {
    this.data = {};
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

  get hasCoordinator() {
    return !!this.data.coordinatorName;
  }
  get contactName() {
    return this.data.coordinatorName || "Intrepid alumni team";
  }
  get contactEyebrow() {
    return this.hasCoordinator ? "Your coordinator" : "Your alumni team";
  }
  get businessHours() {
    return this.data.businessHours || BUSINESS_HOURS;
  }
  get phone() {
    return phoneDigits(this.data.coordinatorPhone);
  }
  get hasPhone() {
    return !!this.phone;
  }
  get phoneIcon() {
    return ICON_PHONE;
  }
  get textIcon() {
    return ICON_TEXT;
  }
  get callLabel() {
    return `Call ${this.contactName}`;
  }
  get textLabel() {
    return `Text ${this.contactName}`;
  }
  /** Coordinator group: always, unless there is no coordinator and the alumni team line shows. */
  get showContactGroup() {
    return this.hasCoordinator || !phoneDigits(this.data.alumniTeamPhone);
  }

  /**
   * Admissions and alumni team direct lines in one list under an "Admissions" heading ("Alumni
   * team" when only that line is set); a line without a number is left out.
   */
  get lines() {
    return [
      {
        key: "admissions",
        title: "Admissions team",
        phone: this.data.admissionsPhone
      },
      {
        key: "alumni-team",
        title: "Alumni team",
        phone: this.data.alumniTeamPhone
      }
    ]
      .map((l) => ({ ...l, digits: phoneDigits(l.phone) }))
      .filter((l) => !!l.digits)
      .map((l) => ({
        key: l.key,
        title: l.title,
        href: `tel:${l.digits}`,
        callLabel: `Call ${l.title}`
      }));
  }
  get hasLines() {
    return this.lines.length > 0;
  }
  get linesHeading() {
    return this.lines[0].key === "admissions" ? "Admissions" : "Alumni team";
  }

  get callHref() {
    return `tel:${this.phone}`;
  }
  get textHref() {
    return `sms:${this.phone}`;
  }

  get whoOptions() {
    return options(WHO, this.who, "who");
  }
  get timeOptions() {
    return options(TIMES, this.bestTime, "time");
  }
  get counterText() {
    return `${this.note.length} of ${NOTE_MAX} characters`;
  }
  get sendDisabled() {
    return this.sending || !this.who || !this.bestTime;
  }
  get sendLabel() {
    if (this.sending) {
      return "Sending…";
    }
    return this.failed ? "Try again" : "Send request";
  }
  get showForm() {
    return !this.sent;
  }
  get confirmationText() {
    return this.alreadyRequested ? ALREADY_MESSAGE : SENT_MESSAGE;
  }
  get noteDescribedBy() {
    return this.sendError
      ? "note-hint note-counter send-error"
      : "note-hint note-counter";
  }

  handleWho(event) {
    this.who = event.target.value;
  }
  handleTime(event) {
    this.bestTime = event.target.value;
  }
  handleNote(event) {
    // Plain text only: shown back as text, never as HTML.
    this.note = (event.target.value || "").slice(0, NOTE_MAX);
  }

  async handleSubmit(event) {
    if (event) {
      event.preventDefault();
    }
    if (this.sendDisabled) {
      return;
    }
    this.sending = true;
    this.sendError = "";
    let result = null;
    try {
      result = await requestCallback({
        sessionToken: getToken(),
        who: this.who,
        bestTime: this.bestTime,
        note: this.note
      });
    } catch {
      result = null;
    }
    this.sending = false;
    if (!result || result.ok !== true) {
      // Keep every input so the same request can be sent again.
      this.failed = true;
      if (isSessionInvalid(result)) {
        clearSession();
        this.sendError = SEND_EXPIRED_MESSAGE;
      } else if (result && result.error === NOT_SENT) {
        this.sendError = NOT_SENT_MESSAGE;
      } else {
        this.sendError = SEND_FAILED_MESSAGE;
      }
      return;
    }
    this.failed = false;
    this.alreadyRequested = result.alreadyRequested === true;
    this.sent = true;
    this.needsFocus = true;
  }

  handleRetry() {
    this.load();
  }
}
