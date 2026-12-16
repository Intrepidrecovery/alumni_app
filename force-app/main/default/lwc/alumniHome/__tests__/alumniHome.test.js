import { createElement } from "lwc";
import AlumniHome from "c/alumniHome";
import getHome from "@salesforce/apex/AlumniAppController.getHome";
import { navigate, setToken, getToken, clearSession } from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.getHome",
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
    const link = el.shadowRoot.querySelector('[data-id="add-date"]');
    expect(link.getAttribute("href")).toBe("/connect/welcome?focus=date");
    expect(el.shadowRoot.querySelector('[data-id="days"]')).toBeNull();
  });

  it("shows the expired message and clears the session when getHome is not ok", async () => {
    getHome.mockResolvedValue({ ok: false, error: "UNAVAILABLE" });
    const el = build();
    await flush();
    expect(
      el.shadowRoot.querySelector('[data-id="message"]').textContent
    ).toContain("This link has expired or isn't valid.");
    expect(getToken()).toBeNull();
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
});
