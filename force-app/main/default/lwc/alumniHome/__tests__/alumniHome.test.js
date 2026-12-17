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
    expect(el.shadowRoot.querySelector('[data-id="days"]').textContent).toBe(
      "87"
    );
    expect(text).toContain("3 days until your 90-day milestone");
    expect(text).toContain("Welcome back, Alex");
    expect(text).toContain("Jordan Lee");
  });

  it("alumniHome shows checked-in state when checkedInToday", async () => {
    getHome.mockResolvedValue({ ...HOME, checkedInToday: true });
    const el = build();
    await flush();
    const card = el.shadowRoot.querySelector('[data-id="checkin-card"]');
    expect(card.textContent).toContain("Checked in today");
    expect(card.textContent).not.toContain("Start check-in");
  });

  it("shows the start check-in link when not checked in", async () => {
    getHome.mockResolvedValue({ ...HOME });
    const el = build();
    await flush();
    const link = el.shadowRoot.querySelector('[data-id="checkin-link"]');
    expect(link.textContent).toContain("Start check-in");
    expect(link.getAttribute("href")).toBe("/connect/check-in");
  });

  it("prompts for a sobriety date when days sober is null", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      daysSober: null,
      daysToNextMilestone: null,
      nextMilestoneLabel: null
    });
    const el = build();
    await flush();
    expect(el.shadowRoot.querySelector('[data-id="days"]')).toBeNull();
    // Opens a small date form on Home, never the first-run screen.
    el.shadowRoot.querySelector('[data-id="add-date"]').click();
    await flush();
    expect(navigate).not.toHaveBeenCalled();
    expect(el.shadowRoot.querySelector('[data-id="date-form"]')).not.toBeNull();
    expect(
      el.shadowRoot.querySelector('[data-id="date-cancel"]').textContent
    ).toContain("Back to home");
  });

  it("alumniHome clears the session when getHome returns SESSION_INVALID", async () => {
    getHome.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    expect(
      el.shadowRoot.querySelector('[data-id="message"]').textContent
    ).toContain("This link has expired or isn't valid.");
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
    expect(el.shadowRoot.querySelector('[data-id="days"]').textContent).toBe(
      "87"
    );
  });

  it("sends the alumnus to first-run when it is still pending", async () => {
    getHome.mockResolvedValue({ ...HOME, needsFirstRun: true });
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/welcome");
  });

  it("only check-in is enabled in quick access", async () => {
    getHome.mockResolvedValue({ ...HOME });
    const el = build();
    await flush();
    const tiles = el.shadowRoot.querySelectorAll('[data-id="tile"]');
    expect(tiles).toHaveLength(5);
    const enabled = Array.from(tiles).filter((t) => t.hasAttribute("href"));
    expect(enabled).toHaveLength(1);
    expect(enabled[0].textContent).toContain("Check-in");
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
      .mockResolvedValueOnce({
        ...HOME,
        daysSober: null,
        daysToNextMilestone: null,
        nextMilestoneLabel: null
      })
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
    expect(el.shadowRoot.querySelector('[data-id="days"]').textContent).toBe(
      "87"
    );
  });

  it("shows a linked error when the sobriety date is refused", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      daysSober: null,
      daysToNextMilestone: null,
      nextMilestoneLabel: null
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
      daysSober: null,
      daysToNextMilestone: null,
      nextMilestoneLabel: null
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
    ).toContain("This link has expired or isn't valid.");
    expect(getToken()).toBeNull();
  });

  it("alumniHome shows the check-ins ring after the Daily check-in card", async () => {
    getHome.mockResolvedValue({
      ...HOME,
      stats: { completedLast30: 7, windowDays: 30, streakDays: 2 }
    });
    const el = build();
    await flush();
    const ring = el.shadowRoot.querySelector("c-alumni-check-in-ring");
    expect(ring).not.toBeNull();
    expect(ring.completed).toBe(7);
    expect(ring.windowDays).toBe(30);
    expect(ring.streak).toBe(2);
    const card = el.shadowRoot.querySelector('[data-id="checkin-card"]');
    expect(card.nextElementSibling).toBe(ring);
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
    expect(
      el.shadowRoot.querySelector('[data-id="checkin-card"]')
    ).not.toBeNull();
    expect(el.shadowRoot.querySelector("c-alumni-check-in-ring")).toBeNull();
  });
});
