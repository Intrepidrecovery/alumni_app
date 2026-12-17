import { createElement } from "lwc";
import AlumniHome from "c/alumniHome";
import getHome from "@salesforce/apex/AlumniAppController.getHome";
import updateSobrietyDate from "@salesforce/apex/AlumniAppController.updateSobrietyDate";
import {
  navigate,
  setToken,
  getToken,
  setVerified,
  clearSession
} from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.getHome",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AlumniAppController.updateSobrietyDate",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("c/alumniSession", () => ({
  ...jest.requireActual("c/alumniSession"),
  navigate: jest.fn()
}));

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

const HOME = {
  ok: true,
  error: null,
  firstName: "Alex",
  daysSober: 87,
  daysToNextMilestone: 3,
  nextMilestoneLabel: "90-day",
  checkedInToday: false,
  coordinatorName: "Jordan Lee",
  needsFirstRun: false
};
const NO_DATE = {
  daysSober: null,
  daysToNextMilestone: null,
  nextMilestoneLabel: null
};
const READING = {
  readingTitle: "One step at a time",
  readingBody: "Just for today, I only need the next small step.",
  readingDate: "2026-12-17"
};

const q = (el, sel) => el.shadowRoot.querySelector(sel);
/** The recovery ring child component, and a node inside its shadow root. */
const recovery = (el) => q(el, "c-alumni-recovery-ring");
const inRecovery = (el, sel) => {
  const child = recovery(el);
  return child ? child.shadowRoot.querySelector(sel) : null;
};
const days = (el) => inRecovery(el, '[data-id="days"]');

function build() {
  const el = createElement("c-alumni-home", { is: AlumniHome });
  document.body.appendChild(el);
  return el;
}

describe("c-alumni-home", () => {
  beforeEach(() => {
    window.sessionStorage.clear();
    clearSession();
    setToken("sess-1");
    setVerified(true);
  });
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("alumniHome shows 87 days and 3 days to 90-day milestone from mocked getHome", async () => {
    getHome.mockResolvedValue({ ...HOME });
    const el = build();
    await flush();
    expect(getHome).toHaveBeenCalledWith({ sessionToken: "sess-1" });
    const text = el.shadowRoot.textContent;
    expect(recovery(el).daysSober).toBe(87);
    expect(recovery(el).daysToNextMilestone).toBe(3);
    expect(recovery(el).nextMilestoneLabel).toBe("90-day");
    expect(days(el).textContent).toBe("87");
    expect(inRecovery(el, "svg").getAttribute("aria-label")).toBe(
      "87 days in recovery. 3 days until your 90-day milestone."
    );
    expect(text).toContain("Welcome back, Alex");
    expect(text).toContain("Jordan Lee");
  });

  it("alumniHome hides the check-in button and shows Checked in today when checkedInToday", async () => {
    getHome.mockResolvedValue({ ...HOME, checkedInToday: true });
    const el = build();
    await flush();
    // Not hidden with CSS: the button is not in the DOM at all.
    expect(q(el, '[data-id="checkin-fab"]')).toBeNull();
    expect(q(el, "a.fab")).toBeNull();
    const done = q(el, '[data-id="checked-in-today"]');
    expect(done.textContent.replace("✓", "").trim()).toBe("Checked in today");
    expect(done.querySelector(".done__icon").textContent).toBe("✓");
    expect(done.querySelector(".done__icon").getAttribute("aria-hidden")).toBe(
      "true"
    );
    // Under the greeting.
    expect(q(el, "header.greeting").contains(done)).toBe(true);
    expect(q(el, ".page").classList.contains("page--fab")).toBe(false);
    // The old Daily check-in card is gone.
    expect(q(el, '[data-id="checkin-card"]')).toBeNull();
  });

  it("shows the floating Check in button when not checked in", async () => {
    getHome.mockResolvedValue({ ...HOME });
    const el = build();
    await flush();
    const fab = q(el, '[data-id="checkin-fab"]');
    expect(fab).not.toBeNull();
    expect(fab.tagName).toBe("A");
    expect(fab.getAttribute("href")).toBe("/connect/check-in");
    expect(fab.textContent.trim()).toBe("Check in");
    expect(fab.getAttribute("tabindex")).toBeNull();
    expect(fab.getAttribute("aria-hidden")).toBeNull();
    expect(fab.querySelector("svg").getAttribute("aria-hidden")).toBe("true");
    expect(q(el, '[data-id="checked-in-today"]')).toBeNull();
    expect(q(el, '[data-id="checkin-card"]')).toBeNull();
    // Extra room at the bottom so the button never covers the last item.
    expect(q(el, ".page").classList.contains("page--fab")).toBe(true);
  });

  it("alumniHome shows the Just for today reading under the greeting, above the stat cards", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      ...READING,
      checkedInToday: true,
      stats: { completedLast30: 7, windowDays: 30, streakDays: 2 }
    });
    const el = build();
    await flush();
    const card = q(el, '[data-id="reading"]');
    expect(card).not.toBeNull();
    expect(card.querySelector("h2").textContent).toBe("Just for today");
    expect(card.getAttribute("aria-labelledby")).toBe(
      card.querySelector("h2").id
    );
    expect(q(el, '[data-id="reading-title"]').tagName).toBe("H3");
    expect(q(el, '[data-id="reading-title"]').textContent).toBe(
      "One step at a time"
    );
    expect(q(el, '[data-id="reading-body"]').textContent).toBe(
      "Just for today, I only need the next small step."
    );
    expect(q(el, '[data-id="reading-date"]').textContent.trim()).toBe(
      "Thursday, December 17"
    );
    const header = q(el, "header.greeting");
    expect(header.nextElementSibling).toBe(card);
    expect(card.nextElementSibling).toBe(q(el, '[data-id="stats"]'));
  });

  it("alumniHome leaves the Just for today card out when there is no reading", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      readingTitle: null,
      readingBody: null,
      readingDate: null
    });
    const el = build();
    await flush();
    expect(q(el, '[data-id="reading"]')).toBeNull();
    expect(el.shadowRoot.textContent).not.toContain("Just for today");
  });

  it("prompts for a sobriety date when days sober is null", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      ...NO_DATE,
      stats: { completedLast30: 4, windowDays: 30, streakDays: 0 }
    });
    const el = build();
    await flush();
    expect(recovery(el)).toBeNull();
    // Compact empty-state card in the Recovery slot, beside the check-ins card.
    const empty = q(el, '[data-id="recovery-empty"]');
    expect(empty.classList.contains("ir-stat")).toBe(true);
    expect(empty.querySelector("h2").textContent).toBe("Recovery");
    const add = q(el, '[data-id="add-date"]');
    expect(add.textContent.trim()).toBe("Add your sobriety date");
    expect(add.classList.contains("ir-btn--outline")).toBe(true);
    const stats = q(el, '[data-id="stats"]');
    expect(stats.classList.contains("ir-stats--single")).toBe(false);
    expect(stats.children[0]).toBe(empty);
    expect(stats.children[1].tagName).toBe("C-ALUMNI-CHECK-IN-RING");
    // Opens a small date form on Home, never the first-run screen.
    el.shadowRoot.querySelector('[data-id="add-date"]').click();
    await flush();
    expect(navigate).not.toHaveBeenCalled();
    expect(el.shadowRoot.querySelector('[data-id="date-form"]')).not.toBeNull();
    expect(
      el.shadowRoot.querySelector('[data-id="date-cancel"]').textContent
    ).toContain("Cancel");
  });

  it("alumniHome clears the session when getHome returns SESSION_INVALID", async () => {
    getHome.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    expect(
      el.shadowRoot.querySelector('[data-id="message"]').textContent
    ).toContain("This link ran out or doesn't work.");
    expect(getToken()).toBeNull();
  });

  it("alumniHome keeps the session and offers a retry when getHome returns UNAVAILABLE", async () => {
    getHome
      .mockResolvedValueOnce({ ok: false, error: "UNAVAILABLE" })
      .mockResolvedValueOnce({ ...HOME });
    const el = build();
    await flush();
    expect(
      el.shadowRoot.querySelector('[data-id="message"]').textContent
    ).toContain("Something went wrong on our side.");
    expect(getToken()).toBe("sess-1");
    const retry = Array.from(el.shadowRoot.querySelectorAll("button")).find(
      (b) => b.textContent.includes("Try again")
    );
    retry.click();
    await flush();
    expect(getHome).toHaveBeenCalledTimes(2);
    expect(days(el).textContent).toBe("87");
  });

  it("sends the alumnus to first-run when it is still pending", async () => {
    getHome.mockResolvedValue({ ...HOME, needsFirstRun: true });
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/welcome");
  });

  it("has no quick access tiles; the coordinator row links to Support", async () => {
    getHome.mockResolvedValue({ ...HOME });
    const el = build();
    await flush();
    expect(el.shadowRoot.querySelectorAll('[data-id="tile"]')).toHaveLength(0);
    expect(el.shadowRoot.textContent).not.toContain("Quick access");
    const heading = q(el, "h2.ir-group");
    expect(heading.textContent).toBe("Your coordinator");
    const row = q(el, '[data-id="coordinator"]');
    expect(row.textContent).toContain("Jordan Lee");
    expect(row.textContent).toContain("Mon–Fri, 8:00 AM–5:00 PM MT");
    const contact = q(el, '[data-id="contact"]');
    expect(contact.tagName).toBe("A");
    expect(contact.getAttribute("href")).toBe("/connect/support");
    expect(contact.textContent.replace(/\s+/g, " ").trim()).toBe(
      "Contact Jordan Lee"
    );
    expect(contact.querySelector(".ir-sr-only").textContent.trim()).toBe(
      "Jordan Lee"
    );
  });

  it("leaves the coordinator row out when there is no coordinator", async () => {
    getHome.mockResolvedValue({ ...HOME, coordinatorName: null });
    const el = build();
    await flush();
    expect(q(el, '[data-id="coordinator"]')).toBeNull();
    expect(el.shadowRoot.textContent).not.toContain("Your coordinator");
  });

  it("sign out clears the session", async () => {
    getHome.mockResolvedValue({ ...HOME });
    const el = build();
    await flush();
    el.shadowRoot.querySelector('[data-id="sign-out"]').click();
    await flush();
    expect(getToken()).toBeNull();
    expect(window.sessionStorage.getItem("intrepidConnect.session")).toBeNull();
    expect(el.shadowRoot.textContent).toContain("You're signed out");
  });

  it("back to /home with an unverified session goes to /verify without calling getHome", async () => {
    clearSession();
    setToken("sess-1");
    build();
    await flush();
    expect(getHome).not.toHaveBeenCalled();
    expect(navigate).toHaveBeenCalledWith("/verify");
    expect(getToken()).toBe("sess-1");
  });

  it("saves only the sobriety date with updateSobrietyDate and reloads Home", async () => {
    getHome
      .mockResolvedValueOnce({ ...HOME, ...NO_DATE })
      .mockResolvedValueOnce({ ...HOME });
    updateSobrietyDate.mockResolvedValue({ ok: true, error: null });
    const el = build();
    await flush();
    el.shadowRoot.querySelector('[data-id="add-date"]').click();
    await flush();
    const input = el.shadowRoot.querySelector('[data-id="sobriety-date"]');
    input.value = "2024-10-05";
    input.dispatchEvent(new CustomEvent("change"));
    await flush();
    el.shadowRoot.querySelector('[data-id="date-save"]').click();
    await flush();
    expect(updateSobrietyDate).toHaveBeenCalledWith({
      sessionToken: "sess-1",
      sobrietyDate: "2024-10-05"
    });
    expect(getHome).toHaveBeenCalledTimes(2);
    expect(days(el).textContent).toBe("87");
    expect(q(el, '[data-id="date-form"]')).toBeNull();
  });

  it("shows a linked error when the sobriety date is refused", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      ...NO_DATE
    });
    updateSobrietyDate.mockResolvedValue({ ok: false, error: "UNAVAILABLE" });
    const el = build();
    await flush();
    el.shadowRoot.querySelector('[data-id="add-date"]').click();
    await flush();
    const input = el.shadowRoot.querySelector('[data-id="sobriety-date"]');
    input.value = "2024-10-05";
    input.dispatchEvent(new CustomEvent("change"));
    await flush();
    el.shadowRoot.querySelector('[data-id="date-save"]').click();
    await flush();
    const err = el.shadowRoot.querySelector('[data-id="date-error"]');
    expect(err.textContent).toContain("We couldn't save that date.");
    const after = el.shadowRoot.querySelector('[data-id="sobriety-date"]');
    expect(after.getAttribute("aria-invalid")).toBe("true");
    expect(after.getAttribute("aria-describedby")).toContain(err.id);
  });

  it("clears the session when saving the sobriety date returns SESSION_INVALID", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      ...NO_DATE
    });
    updateSobrietyDate.mockResolvedValue({
      ok: false,
      error: "SESSION_INVALID"
    });
    const el = build();
    await flush();
    el.shadowRoot.querySelector('[data-id="add-date"]').click();
    await flush();
    const input = el.shadowRoot.querySelector('[data-id="sobriety-date"]');
    input.value = "2024-10-05";
    input.dispatchEvent(new CustomEvent("change"));
    await flush();
    el.shadowRoot.querySelector('[data-id="date-save"]').click();
    await flush();
    expect(
      el.shadowRoot.querySelector('[data-id="message"]').textContent
    ).toContain("This link ran out or doesn't work.");
    expect(getToken()).toBeNull();
  });

  it("alumniHome shows the Recovery and Check-ins cards side by side", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      stats: { completedLast30: 7, windowDays: 30, streakDays: 2 }
    });
    const el = build();
    await flush();
    const stats = q(el, '[data-id="stats"]');
    expect(stats.classList.contains("ir-stats")).toBe(true);
    expect(stats.classList.contains("ir-stats--single")).toBe(false);
    const ring = q(el, "c-alumni-check-in-ring");
    expect(ring).not.toBeNull();
    expect(ring.completed).toBe(7);
    expect(ring.windowDays).toBe(30);
    expect(ring.streak).toBe(2);
    expect(Array.from(stats.children)).toEqual([recovery(el), ring]);
    expect(
      ring.shadowRoot.querySelector("svg").getAttribute("aria-label")
    ).toBe("7 of the last 30 days checked in. 2-day streak.");
    expect(inRecovery(el, "svg").getAttribute("aria-label")).toBe(
      "87 days in recovery. 3 days until your 90-day milestone."
    );
    // Above the coordinator heading.
    expect(stats.nextElementSibling).toBe(q(el, "h2.ir-group"));
  });

  it("alumniHome shows the ring at 0 for someone with no check-ins yet", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      stats: { completedLast30: 0, windowDays: 30, streakDays: 0 }
    });
    const el = build();
    await flush();
    const ring = el.shadowRoot.querySelector("c-alumni-check-in-ring");
    expect(ring).not.toBeNull();
    expect(ring.completed).toBe(0);
  });

  it("alumniHome leaves the ring out when stats are missing", async () => {
    getHome.mockResolvedValue({ ...HOME, stats: null });
    const el = build();
    await flush();
    expect(recovery(el)).not.toBeNull();
    expect(el.shadowRoot.querySelector("c-alumni-check-in-ring")).toBeNull();
    expect(
      q(el, '[data-id="stats"]').classList.contains("ir-stats--single")
    ).toBe(true);
  });
});
