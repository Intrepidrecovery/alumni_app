import { createElement } from "lwc";
import AlumniRecovery from "c/alumniRecovery";
import getRecovery from "@salesforce/apex/AlumniAppController.getRecovery";
import updateSobrietyDate from "@salesforce/apex/AlumniAppController.updateSobrietyDate";
import {
  navigate,
  setToken,
  getToken,
  setVerified,
  clearSession
} from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.getRecovery",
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

function days(checkedIdx) {
  const out = [];
  for (let i = 0; i < 30; i++) {
    const d = new Date(2026, 10, 18 + i);
    const iso = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
    out.push({ day: iso, checkedIn: checkedIdx.includes(i) });
  }
  return out;
}

const MILESTONES = [
  { label: "30 days", days: 30, reached: true, daysAway: 0 },
  { label: "60 days", days: 60, reached: true, daysAway: 0 },
  { label: "90 days", days: 90, reached: true, daysAway: 0 },
  { label: "6 months", days: 180, reached: false, daysAway: 80 },
  { label: "1 year", days: 365, reached: false, daysAway: 265 }
];

const DATA = {
  ok: true,
  error: null,
  daysSober: 100,
  sobrietyDate: "2026-09-08",
  daysToNextMilestone: 80,
  nextMilestoneLabel: "6 months",
  milestones: MILESTONES,
  checkInDays: days([0, 1, 2, 10, 20, 29])
};
const NO_DATE = {
  ok: true,
  error: null,
  daysSober: null,
  sobrietyDate: null,
  daysToNextMilestone: null,
  nextMilestoneLabel: null,
  milestones: [],
  checkInDays: days([])
};

const q = (el, sel) => el.shadowRoot.querySelector(sel);
const qa = (el, sel) => Array.from(el.shadowRoot.querySelectorAll(sel));

function build() {
  const el = createElement("c-alumni-recovery", { is: AlumniRecovery });
  document.body.appendChild(el);
  return el;
}

async function typeDate(el, value) {
  const input = q(el, '[data-id="sobriety-date"]');
  input.value = value;
  input.dispatchEvent(new CustomEvent("change"));
  await flush();
}

describe("c-alumni-recovery", () => {
  beforeEach(() => {
    jest.clearAllMocks();
    clearSession();
    setToken("sess-1");
    setVerified(true);
  });
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("uses the shell with the Recovery tab active and calls getRecovery with the token only", async () => {
    getRecovery.mockResolvedValue({ ...DATA });
    const el = build();
    await flush();
    expect(q(el, "c-alumni-shell").active).toBe("recovery");
    expect(getRecovery).toHaveBeenCalledWith({ sessionToken: "sess-1" });
    expect(q(el, "h1").textContent).toBe("My recovery");
  });

  it("shows the big ring with days and the next milestone sentence", async () => {
    getRecovery.mockResolvedValue({ ...DATA });
    const el = build();
    await flush();
    expect(q(el, '[data-id="days"]').textContent).toBe("100");
    expect(q(el, '[data-id="next-milestone"]').textContent.trim()).toBe(
      "80 days until your 6 month mark."
    );
    const svg = q(el, '[data-id="ring"]');
    expect(svg.getAttribute("role")).toBe("img");
    expect(svg.getAttribute("aria-label")).toBe(
      "100 days in recovery. 80 days until your 6 month mark."
    );
  });

  it("lists the milestones with reached and next markers", async () => {
    getRecovery.mockResolvedValue({ ...DATA });
    const el = build();
    await flush();
    const items = qa(el, '[data-id="milestone"]');
    expect(items.map((i) => i.dataset.state)).toEqual([
      "reached",
      "reached",
      "reached",
      "next",
      "future"
    ]);
    expect(items[0].textContent).toContain("30 days");
    expect(items[0].textContent).toContain("Done");
    expect(items[3].textContent).toContain("6 months");
    expect(items[3].textContent).toContain("In 80 days");
    expect(items[3].textContent).toContain(", next milestone");
    expect(items[3].querySelector(".ms__tag").textContent).toBe("Next");
    expect(items[4].textContent).toContain("In 265 days");
    expect(items[0].querySelector(".ms__dot").getAttribute("aria-hidden")).toBe(
      "true"
    );
  });

  it("draws 30 dots with completed days gold and today outlined, with a full-sentence label", async () => {
    getRecovery.mockResolvedValue({ ...DATA });
    const el = build();
    await flush();
    const grid = q(el, '[data-id="dots"]');
    expect(grid.getAttribute("role")).toBe("img");
    expect(grid.getAttribute("aria-label")).toBe(
      "You checked in on 6 of the last 30 days. You have checked in today."
    );
    const dots = qa(el, '[data-id="dot"]');
    expect(dots).toHaveLength(30);
    expect(dots.filter((d) => d.className.includes("dot--done"))).toHaveLength(
      6
    );
    const today = dots.filter((d) => d.className.includes("dot--today"));
    expect(today).toHaveLength(1);
    expect(dots.indexOf(today[0])).toBe(29);
    expect(q(el, '[data-id="dots-caption"]').textContent).toContain(
      "6 of 30 days"
    );
  });

  it("says today is still open when there is no check-in today", async () => {
    getRecovery.mockResolvedValue({ ...DATA, checkInDays: days([3]) });
    const el = build();
    await flush();
    expect(q(el, '[data-id="dots"]').getAttribute("aria-label")).toBe(
      "You checked in on 1 of the last 30 days. You haven't checked in yet today."
    );
  });

  it("shows the sobriety date and changes it with the same validation as Home", async () => {
    getRecovery.mockResolvedValue({ ...DATA });
    updateSobrietyDate.mockResolvedValue({ ok: true, error: null });
    const el = build();
    await flush();
    expect(q(el, '[data-id="sobriety-date-text"]').textContent).toBe(
      "September 8, 2026"
    );
    q(el, '[data-id="change-date"]').click();
    await flush();
    const input = q(el, '[data-id="sobriety-date"]');
    expect(input.value).toBe("2026-09-08");
    await typeDate(el, "2999-01-01");
    q(el, '[data-id="date-form"]').dispatchEvent(new CustomEvent("submit"));
    await flush();
    expect(q(el, '[data-id="date-error"]').textContent.trim()).toBe(
      "Please choose a date that isn't in the future."
    );
    expect(input.getAttribute("aria-invalid")).toBe("true");
    expect(updateSobrietyDate).not.toHaveBeenCalled();

    await typeDate(el, "2026-08-01");
    let resolveReload;
    getRecovery.mockReturnValue(
      new Promise((r) => {
        resolveReload = r;
      })
    );
    q(el, '[data-id="date-form"]').dispatchEvent(new CustomEvent("submit"));
    await flush();
    // While the page reloads after the save it stays on screen (no "Loading…").
    expect(q(el, '[data-id="loading"]')).toBeNull();
    expect(el.shadowRoot.textContent).not.toContain("Loading");
    expect(q(el, '[data-id="ring"]')).not.toBeNull();
    resolveReload({ ...DATA, daysSober: 138 });
    await flush();
    expect(el.shadowRoot.activeElement).toBe(q(el, '[data-id="date-title"]'));
    expect(updateSobrietyDate).toHaveBeenCalledWith({
      sessionToken: "sess-1",
      sobrietyDate: "2026-08-01"
    });
    expect(getRecovery).toHaveBeenCalledTimes(2);
    expect(q(el, '[data-id="date-form"]')).toBeNull();
    expect(q(el, '[data-id="days"]').textContent).toBe("138");
  });

  it("keeps the form and shows the plain error when the date can't be saved", async () => {
    getRecovery.mockResolvedValue({ ...DATA });
    updateSobrietyDate.mockResolvedValue({ ok: false, error: "UNAVAILABLE" });
    const el = build();
    await flush();
    q(el, '[data-id="change-date"]').click();
    await flush();
    await typeDate(el, "2026-08-01");
    q(el, '[data-id="date-form"]').dispatchEvent(new CustomEvent("submit"));
    await flush();
    expect(q(el, '[data-id="date-error"]').textContent.trim()).toBe(
      "We couldn't save that date. Please check it and try again."
    );
    expect(q(el, '[data-id="sobriety-date"]').value).toBe("2026-08-01");
    expect(getToken()).toBe("sess-1");
  });

  it("an expired session while saving shows the expired-link message", async () => {
    getRecovery.mockResolvedValue({ ...DATA });
    updateSobrietyDate.mockResolvedValue({
      ok: false,
      error: "SESSION_INVALID"
    });
    const el = build();
    await flush();
    q(el, '[data-id="change-date"]').click();
    await flush();
    await typeDate(el, "2026-08-01");
    q(el, '[data-id="date-form"]').dispatchEvent(new CustomEvent("submit"));
    await flush();
    expect(getToken()).toBeNull();
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link ran out"
    );
  });

  it("shows a friendly empty state with the add-date form when there is no date", async () => {
    getRecovery.mockResolvedValue({ ...NO_DATE });
    updateSobrietyDate.mockResolvedValue({ ok: true, error: null });
    const el = build();
    await flush();
    expect(q(el, '[data-id="ring"]')).toBeNull();
    expect(q(el, '[data-id="milestone"]')).toBeNull();
    const empty = q(el, '[data-id="empty"]');
    expect(empty.textContent).toContain("Add your sobriety date");
    expect(q(el, '[data-id="date-form"]')).not.toBeNull();
    expect(q(el, '[data-id="date-cancel"]')).toBeNull();
    expect(q(el, '[data-id="date-save"]').disabled).toBe(true);
    expect(qa(el, '[data-id="dot"]')).toHaveLength(30);
    await typeDate(el, "2026-12-01");
    expect(q(el, '[data-id="date-save"]').disabled).toBe(false);
    getRecovery.mockResolvedValue({ ...DATA, daysSober: 16 });
    q(el, '[data-id="date-form"]').dispatchEvent(new CustomEvent("submit"));
    await flush();
    expect(updateSobrietyDate).toHaveBeenCalled();
    expect(q(el, '[data-id="days"]').textContent).toBe("16");
  });

  it("SESSION_INVALID on load clears the session and shows the expired message", async () => {
    getRecovery.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    expect(getToken()).toBeNull();
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link ran out"
    );
    expect(q(el, '[data-id="retry"]')).toBeNull();
  });

  it("a temporary failure keeps the session and offers a retry", async () => {
    getRecovery.mockResolvedValueOnce({ ok: false, error: "UNAVAILABLE" });
    const el = build();
    await flush();
    expect(getToken()).toBe("sess-1");
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "Something went wrong"
    );
    getRecovery.mockResolvedValueOnce({ ...DATA });
    q(el, '[data-id="retry"]').click();
    await flush();
    expect(q(el, '[data-id="days"]').textContent).toBe("100");
  });

  it("a network error is treated as temporary", async () => {
    getRecovery.mockRejectedValue(new Error("offline"));
    const el = build();
    await flush();
    expect(getToken()).toBe("sess-1");
    expect(q(el, '[data-id="retry"]')).not.toBeNull();
  });

  it("without a session shows the expired message and calls nothing", async () => {
    clearSession();
    const el = build();
    await flush();
    expect(getRecovery).not.toHaveBeenCalled();
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link ran out"
    );
  });

  it("an unverified session goes to /verify", async () => {
    clearSession();
    setToken("sess-1");
    build();
    await flush();
    expect(getRecovery).not.toHaveBeenCalled();
    expect(navigate).toHaveBeenCalledWith("/verify");
  });
});
