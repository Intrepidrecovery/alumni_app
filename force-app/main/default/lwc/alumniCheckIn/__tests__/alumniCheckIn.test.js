import { createElement } from "lwc";

const SAVE_FAILED =
  "We couldn't save your check-in. Nothing was sent. Please try again. If it keeps failing, your link may have run out. Ask your coordinator for a new one. Need help now? Call or text 988.";
import AlumniCheckIn from "c/alumniCheckIn";
import submitCheckIn from "@salesforce/apex/AlumniAppController.submitCheckIn";
import {
  navigate,
  setToken,
  getToken,
  setVerified,
  clearSession
} from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.submitCheckIn",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

jest.mock("c/alumniSession", () => ({
  ...jest.requireActual("c/alumniSession"),
  navigate: jest.fn()
}));

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

function build() {
  const el = createElement("c-alumni-check-in", { is: AlumniCheckIn });
  document.body.appendChild(el);
  return el;
}
const q = (el, sel) => el.shadowRoot.querySelector(sel);
const choose = (el, name, value) =>
  q(el, `input[name="${name}"][value="${value}"]`).click();

describe("c-alumni-check-in", () => {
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

  it("alumniCheckIn requires mood and cravings before enabling submit", async () => {
    const el = build();
    await flush();
    const submit = () => q(el, '[data-id="submit"]');
    expect(submit().disabled).toBe(true);
    choose(el, "mood", "Good");
    await flush();
    expect(submit().disabled).toBe(true);
    choose(el, "cravings", "Mild");
    await flush();
    expect(submit().disabled).toBe(false);
  });

  it("alumniCheckIn sends Need support for the I need support option", async () => {
    submitCheckIn.mockResolvedValue({ ok: true, showSupport: true });
    const el = build();
    await flush();
    const label = q(el, 'label[data-mood="Need support"]');
    expect(label.textContent).toContain("I need support");
    choose(el, "mood", "Need support");
    choose(el, "cravings", "None");
    const note = q(el, '[data-id="note"]');
    note.value = "Rough day";
    note.dispatchEvent(new CustomEvent("input"));
    q(el, '[data-id="follow-up"]').click();
    await flush();
    q(el, '[data-id="submit"]').click();
    await flush();
    expect(submitCheckIn).toHaveBeenCalledWith({
      sessionToken: "sess-1",
      mood: "Need support",
      cravings: "None",
      note: "Rough day",
      wantsFollowUp: true
    });
  });

  it("alumniCheckIn shows 988 and the not-monitored notice when showSupport is true", async () => {
    submitCheckIn.mockResolvedValue({ ok: true, showSupport: true });
    const el = build();
    await flush();
    choose(el, "mood", "Struggling");
    choose(el, "cravings", "High");
    await flush();
    q(el, '[data-id="submit"]').click();
    await flush();
    const panel = q(el, '[data-id="support"]');
    expect(panel).not.toBeNull();
    expect(panel.textContent).toContain("988");
    expect(panel.textContent).toContain("not monitored 24/7");
    expect(panel.textContent).toContain("Mon–Fri 8:00 AM–5:00 PM MT");
    expect(
      q(el, ".support__notice").textContent.replace(/\s+/g, " ").trim()
    ).toBe(
      "This app is not monitored 24/7. Our team responds during business hours, Mon–Fri 8:00 AM–5:00 PM MT. If you need help now, call or text 988."
    );
    expect(panel.textContent).not.toMatch(
      /reads check-ins|coordinator (sees|will see)/i
    );
    expect(q(el, 'a[href="tel:988"]')).not.toBeNull();
    expect(q(el, 'a[href="sms:988"]')).not.toBeNull();
    expect(q(el, 'a[href="tel:911"]')).not.toBeNull();
    expect(panel.querySelector("h2").textContent).toBe(
      "Help is here right now"
    );
    expect(panel.textContent.replace(/\s+/g, " ")).toContain(
      "If you are in danger right now, call 911."
    );
  });

  it("alumniCheckIn does not show the support panel when showSupport is false", async () => {
    submitCheckIn.mockResolvedValue({ ok: true, showSupport: false });
    const el = build();
    await flush();
    choose(el, "mood", "Great");
    choose(el, "cravings", "None");
    await flush();
    q(el, '[data-id="submit"]').click();
    await flush();
    expect(q(el, '[data-id="confirmation"]').textContent).toContain(
      "Thanks for checking in"
    );
    expect(q(el, '[data-id="support"]')).toBeNull();
  });

  it("counts note characters up to 2,000", async () => {
    const el = build();
    await flush();
    const note = q(el, '[data-id="note"]');
    expect(note.getAttribute("maxlength")).toBe("2000");
    note.value = "abc";
    note.dispatchEvent(new CustomEvent("input"));
    await flush();
    expect(q(el, '[data-id="counter"]').textContent).toContain("3 of 2,000");
  });

  async function fillAndSubmit(el, mood, cravings, note) {
    choose(el, "mood", mood);
    choose(el, "cravings", cravings);
    if (note) {
      const n = q(el, '[data-id="note"]');
      n.value = note;
      n.dispatchEvent(new CustomEvent("input"));
    }
    await flush();
    q(el, '[data-id="submit"]').click();
    await flush();
  }

  it("alumniCheckIn shows 988 and keeps the answers when submit throws", async () => {
    submitCheckIn.mockRejectedValue(new Error("network"));
    const el = build();
    await flush();
    await fillAndSubmit(el, "Struggling", "Mild", "Hard day");
    expect(q(el, '[data-id="support"]').textContent).toContain("988");
    expect(q(el, '[data-id="error"]').textContent).toBe(SAVE_FAILED);
    expect(
      q(el, '[data-id="error"]')
        .closest('[role="alert"]')
        .getAttribute("aria-live")
    ).toBe("assertive");
    expect(q(el, '[data-id="confirmation"]')).toBeNull();
    expect(q(el, 'input[name="mood"][value="Struggling"]').checked).toBe(true);
    expect(q(el, 'input[name="cravings"][value="Mild"]').checked).toBe(true);
    expect(q(el, '[data-id="note"]').value).toBe("Hard day");
    expect(q(el, '[data-id="submit"]').disabled).toBe(false);
  });

  it("alumniCheckIn shows the support panel when ok:false and showSupport is true", async () => {
    submitCheckIn.mockResolvedValue({
      ok: false,
      showSupport: true,
      error: "UNAVAILABLE"
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Okay", "High");
    expect(q(el, '[data-id="support"]')).not.toBeNull();
    expect(el.shadowRoot.textContent).not.toContain("Your check-in is saved");
  });

  it("alumniCheckIn shows the support panel for Struggling even when showSupport is false", async () => {
    submitCheckIn.mockResolvedValue({ ok: true, showSupport: false });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Struggling", "None");
    expect(q(el, '[data-id="support"]')).not.toBeNull();
  });

  it("alumniCheckIn retry re-sends the same answers after a failed save", async () => {
    submitCheckIn
      .mockResolvedValueOnce({
        ok: false,
        showSupport: false,
        error: "UNAVAILABLE"
      })
      .mockResolvedValueOnce({ ok: true, showSupport: false });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Good", "None", "Fine");
    expect(q(el, '[data-id="support"]')).toBeNull();
    expect(q(el, '[data-id="error"]').textContent).toBe(SAVE_FAILED);
    expect(q(el, '[data-id="confirmation"]')).toBeNull();
    expect(q(el, '[data-id="submit"]').textContent).toContain("Try again");
    q(el, '[data-id="submit"]').click();
    await flush();
    expect(submitCheckIn).toHaveBeenCalledTimes(2);
    expect(submitCheckIn.mock.calls[1][0]).toEqual(
      submitCheckIn.mock.calls[0][0]
    );
    expect(q(el, '[data-id="confirmation"]').textContent).toContain(
      "Thanks for checking in"
    );
  });

  it("alumniCheckIn sends an unverified session to /verify", async () => {
    clearSession();
    setToken("sess-1");
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/verify");
    expect(getToken()).toBe("sess-1");
  });

  it("alumniCheckIn says the link has expired on SESSION_INVALID and keeps the answers and 988", async () => {
    submitCheckIn.mockResolvedValue({
      ok: false,
      showSupport: true,
      error: "SESSION_INVALID"
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Struggling", "High", "Hard day");
    const err = q(el, '[data-id="error"]').textContent;
    expect(err).toContain("Nothing was sent.");
    expect(err).toContain("Your link ran out.");
    expect(err).toContain("ask your coordinator for a new one");
    expect(err).not.toMatch(/coordinator (hasn't seen|sees|will see)/);
    expect(err).toContain("988");
    expect(err).not.toBe(SAVE_FAILED);
    expect(q(el, '[data-id="support"]')).not.toBeNull();
    expect(q(el, '[data-id="note"]').value).toBe("Hard day");
    expect(getToken()).toBeNull();
  });

  const STATS = { completedLast30: 12, windowDays: 30, streakDays: 3 };
  const follows = (a, b) =>
    !!(a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING);

  it("alumniCheckIn shows the check-ins ring after the thanks card", async () => {
    submitCheckIn.mockResolvedValue({
      ok: true,
      showSupport: false,
      stats: STATS
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Good", "None");
    const ring = q(el, "c-alumni-check-in-ring");
    expect(ring).not.toBeNull();
    expect(ring.completed).toBe(12);
    expect(ring.windowDays).toBe(30);
    expect(ring.streak).toBe(3);
    const thanks = q(el, '[data-id="confirmation"]');
    const back = q(el, "a.back");
    expect(follows(thanks, ring)).toBe(true);
    expect(follows(ring, back)).toBe(true);
  });

  it("alumniCheckIn keeps the support panel directly after the thanks card, before the ring", async () => {
    submitCheckIn.mockResolvedValue({
      ok: true,
      showSupport: true,
      stats: STATS
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Struggling", "High");
    const thanks = q(el, '[data-id="confirmation"]');
    const support = q(el, '[data-id="support"]');
    const ring = q(el, "c-alumni-check-in-ring");
    const stats = q(el, '[data-id="stats"]');
    expect(support).not.toBeNull();
    expect(ring).not.toBeNull();
    expect(thanks.nextElementSibling).toBe(support);
    expect(support.nextElementSibling).toBe(stats);
    expect(stats.contains(ring)).toBe(true);
    expect(follows(ring, q(el, "a.back"))).toBe(true);
  });

  const RECOVERY = {
    daysSober: 100,
    daysToNextMilestone: 80,
    nextMilestoneLabel: "6 months"
  };

  it("alumniCheckIn shows the Recovery and Check-ins cards side by side after the support panel", async () => {
    submitCheckIn.mockResolvedValue({
      ok: true,
      showSupport: true,
      stats: STATS,
      ...RECOVERY
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Struggling", "High");
    const thanks = q(el, '[data-id="confirmation"]');
    const support = q(el, '[data-id="support"]');
    const stats = q(el, '[data-id="stats"]');
    const recovery = q(el, "c-alumni-recovery-ring");
    const ring = q(el, "c-alumni-check-in-ring");
    // Order preserved: thanks, support, then the cards, then Back to home.
    expect(thanks.nextElementSibling).toBe(support);
    expect(support.nextElementSibling).toBe(stats);
    expect(follows(stats, q(el, "a.back"))).toBe(true);
    expect(stats.classList.contains("ir-stats")).toBe(true);
    expect(stats.classList.contains("ir-stats--single")).toBe(false);
    expect(Array.from(stats.children)).toEqual([recovery, ring]);
    expect(recovery.daysSober).toBe(100);
    expect(recovery.daysToNextMilestone).toBe(80);
    expect(recovery.nextMilestoneLabel).toBe("6 months");
    expect(
      recovery.shadowRoot.querySelector("svg").getAttribute("aria-label")
    ).toBe("100 days in recovery. 80 days until your 6 months milestone.");
    expect(
      ring.shadowRoot.querySelector("svg").getAttribute("aria-label")
    ).toBe("12 of the last 30 days checked in. 3-day streak.");
  });

  it("alumniCheckIn shows the cards straight after the thanks card when there is no support panel", async () => {
    submitCheckIn.mockResolvedValue({
      ok: true,
      showSupport: false,
      stats: STATS,
      ...RECOVERY
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Good", "None");
    const thanks = q(el, '[data-id="confirmation"]');
    expect(q(el, '[data-id="support"]')).toBeNull();
    expect(thanks.nextElementSibling).toBe(q(el, '[data-id="stats"]'));
    expect(q(el, "c-alumni-recovery-ring")).not.toBeNull();
  });

  it("alumniCheckIn shows only the check-ins card, full width, without days in recovery", async () => {
    submitCheckIn.mockResolvedValue({
      ok: true,
      showSupport: false,
      stats: STATS,
      daysSober: null,
      daysToNextMilestone: null,
      nextMilestoneLabel: null
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Good", "None");
    const stats = q(el, '[data-id="stats"]');
    expect(q(el, "c-alumni-recovery-ring")).toBeNull();
    expect(stats.classList.contains("ir-stats--single")).toBe(true);
    expect(Array.from(stats.children)).toEqual([
      q(el, "c-alumni-check-in-ring")
    ]);
  });

  it("alumniCheckIn shows no cards when the save fails, even with days in the result", async () => {
    submitCheckIn.mockResolvedValue({
      ok: false,
      showSupport: false,
      error: "UNAVAILABLE",
      stats: STATS,
      ...RECOVERY
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Good", "None");
    expect(q(el, '[data-id="stats"]')).toBeNull();
    expect(q(el, "c-alumni-recovery-ring")).toBeNull();
  });

  it("alumniCheckIn shows no ring when the result has no stats", async () => {
    submitCheckIn.mockResolvedValue({ ok: true, showSupport: false });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Good", "None");
    expect(q(el, '[data-id="confirmation"]')).not.toBeNull();
    expect(q(el, "c-alumni-check-in-ring")).toBeNull();
    expect(q(el, '[data-id="stats"]')).toBeNull();
  });

  it("alumniCheckIn shows no ring when the save fails", async () => {
    submitCheckIn.mockResolvedValue({
      ok: false,
      showSupport: false,
      error: "UNAVAILABLE",
      stats: STATS
    });
    const el = build();
    await flush();
    await fillAndSubmit(el, "Good", "None");
    expect(q(el, "c-alumni-check-in-ring")).toBeNull();
  });
});
