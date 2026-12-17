import { createElement } from "lwc";
import AlumniSupport from "c/alumniSupport";
import getSupport from "@salesforce/apex/AlumniAppController.getSupport";
import requestCallback from "@salesforce/apex/AlumniAppController.requestCallback";
import {
  navigate,
  setToken,
  getToken,
  setVerified,
  clearSession
} from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.getSupport",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/AlumniAppController.requestCallback",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("c/alumniSession", () => ({
  ...jest.requireActual("c/alumniSession"),
  navigate: jest.fn()
}));

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

const SUPPORT = {
  ok: true,
  error: null,
  coordinatorName: "Sample Coordinator",
  coordinatorPhone: "(303) 555-0142",
  businessHours: "Mon–Fri, 8:00 AM–5:00 PM MT"
};

const q = (el, sel) => el.shadowRoot.querySelector(sel);
const qa = (el, sel) => Array.from(el.shadowRoot.querySelectorAll(sel));

function build() {
  const el = createElement("c-alumni-support", { is: AlumniSupport });
  document.body.appendChild(el);
  return el;
}

function pick(el, name, value) {
  const input = q(el, `input[name="${name}"][value="${value}"]`);
  input.checked = true;
  input.dispatchEvent(new CustomEvent("change"));
}

async function typeNote(el, text) {
  const ta = q(el, '[data-id="note"]');
  ta.value = text;
  ta.dispatchEvent(new CustomEvent("input"));
  await flush();
}

function submit(el) {
  q(el, '[data-id="callback-form"]').dispatchEvent(new CustomEvent("submit"));
}

/** No help banner at the top; the quiet emergency section is the last thing on the page. */
function expectEmergencyLast(el) {
  expect(q(el, ".ir-help")).toBeNull();
  expect(q(el, '[data-id="support"]')).toBeNull();
  expect(el.shadowRoot.textContent).not.toContain("Need help now?");
  const page = q(el, ".ir-page");
  const sos = q(el, '[data-id="emergency"]');
  expect(sos).not.toBeNull();
  expect(page.lastElementChild).toBe(sos);
  expect(sos.querySelector("h2").textContent).toBe("In an emergency");
  const rows = Array.from(sos.querySelectorAll("li"));
  expect(rows).toHaveLength(2);
  const call988 = rows[0].querySelector('[data-id="call-988"]');
  expect(call988.getAttribute("href")).toBe("tel:988");
  expect(call988.className).toContain("ir-row");
  expect(call988.querySelector(".ir-row__title").textContent).toBe(
    "Call or text 988"
  );
  expect(call988.querySelector(".ir-row__desc").textContent).toBe(
    "Suicide & Crisis Lifeline"
  );
  expect(
    rows[0].querySelector('[data-id="text-988"]').getAttribute("href")
  ).toBe("sms:988");
  const call911 = rows[1].querySelector('[data-id="call-911"]');
  expect(call911.getAttribute("href")).toBe("tel:911");
  expect(call911.className).toContain("ir-row");
  expect(call911.textContent).toContain("Call 911 if you are in danger");
  // The 24/7 notice sits under the two rows, at the very end.
  const notice = q(el, '[data-id="notice"]');
  expect(sos.lastElementChild).toBe(notice);
  expect(notice.textContent.replace(/\s+/g, " ").trim()).toBe(
    "This app is not monitored 24/7. Our team responds during business hours, Mon–Fri 8:00 AM–5:00 PM MT. If you need help now, call or text 988."
  );
  expect(el.shadowRoot.textContent).not.toMatch(
    /reads check-ins|coordinator (sees|will see)/i
  );
}

describe("c-alumni-support", () => {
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

  it("uses the shell with the Support tab active and the emergency section last", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    const el = build();
    await flush();
    expect(q(el, "c-alumni-shell").active).toBe("support");
    expect(getSupport).toHaveBeenCalledWith({ sessionToken: "sess-1" });
    expect(q(el, "h1").textContent).toBe("Support");
    expectEmergencyLast(el);
  });

  it("shows the coordinator with hours and Call / Text links when there is a phone", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    const el = build();
    await flush();
    const card = q(el, '[data-id="coordinator"]');
    expect(card.textContent).toContain("Sample Coordinator");
    expect(card.textContent).toContain("Mon–Fri, 8:00 AM–5:00 PM MT");
    const call = card.querySelector('[data-id="call"]');
    const text = card.querySelector('[data-id="text"]');
    expect(call.getAttribute("href")).toBe("tel:3035550142");
    expect(text.getAttribute("href")).toBe("sms:3035550142");
    expect(call.textContent).toContain("Call");
    expect(text.textContent).toContain("Text");
    // Icon + short label; the accessible name keeps the coordinator's name.
    expect(call.getAttribute("aria-label")).toBe("Call Sample Coordinator");
    expect(text.getAttribute("aria-label")).toBe("Text Sample Coordinator");
    expect(call.querySelector("svg").getAttribute("aria-hidden")).toBe("true");
    // A list row under the "Your coordinator" group heading.
    expect(card.className).toContain("ir-row");
    expect(q(el, "h2.ir-group").textContent).toBe("Your coordinator");
  });

  it("has no Call or Text link without a phone, and a team card without a coordinator", async () => {
    getSupport.mockResolvedValue({
      ...SUPPORT,
      coordinatorName: null,
      coordinatorPhone: null
    });
    const el = build();
    await flush();
    const card = q(el, '[data-id="coordinator"]');
    expect(card.textContent).toContain("Intrepid alumni team");
    expect(card.textContent).toContain("Mon–Fri, 8:00 AM–5:00 PM MT");
    expect(card.querySelector('[data-id="call"]')).toBeNull();
    expect(card.querySelector('[data-id="text"]')).toBeNull();
  });

  it("lists coordinator, admissions and alumni team rows in order, before the call back card", async () => {
    getSupport.mockResolvedValue({
      ...SUPPORT,
      admissionsPhone: "(303) 555-0142",
      alumniTeamPhone: "303-555-0143"
    });
    const el = build();
    await flush();
    const headings = qa(el, "h2.ir-group").map((h) => h.textContent);
    expect(headings).toEqual([
      "Your coordinator",
      "Admissions",
      "In an emergency"
    ]);
    const rowIds = qa(el, ".ir-row[data-id]").map((r) => r.dataset.id);
    expect(rowIds).toEqual([
      "coordinator",
      "admissions",
      "alumni-team",
      "call-988",
      "call-911"
    ]);
    const adm = q(el, '[data-id="admissions"]');
    expect(adm.textContent).toContain("Admissions team");
    expect(adm.textContent).toContain("Direct line");
    const admCall = adm.querySelector('[data-id="line-call"]');
    expect(admCall.getAttribute("href")).toBe("tel:3035550142");
    expect(admCall.getAttribute("aria-label")).toBe("Call Admissions team");
    const team = q(el, '[data-id="alumni-team"]');
    // The alumni team line sits in the Admissions list, right after the admissions row.
    expect(team.closest("ul")).toBe(adm.closest("ul"));
    expect(adm.closest("li").nextElementSibling).toBe(team.closest("li"));
    expect(team.textContent).toContain("Alumni team");
    const teamCall = team.querySelector('[data-id="line-call"]');
    expect(teamCall.getAttribute("href")).toBe("tel:3035550143");
    expect(teamCall.getAttribute("aria-label")).toBe("Call Alumni team");
    // Rows come before the call back card, and the emergency section is last.
    const cardTitle = q(el, "#cb-title") || qa(el, "h2.ir-card__title")[0];
    expect(cardTitle.textContent).toBe("Ask for a call back");
    const order = (a, b) =>
      a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING;
    expect(order(team, cardTitle)).toBeTruthy();
    expect(order(cardTitle, q(el, '[data-id="emergency"]'))).toBeTruthy();
    expectEmergencyLast(el);
  });

  it("hides a line with no number and never shows a Call button without one", async () => {
    getSupport.mockResolvedValue({
      ...SUPPORT,
      admissionsPhone: "(303) 555-0142",
      alumniTeamPhone: null
    });
    const el = build();
    await flush();
    expect(q(el, '[data-id="admissions"]')).not.toBeNull();
    expect(q(el, '[data-id="alumni-team"]')).toBeNull();
    expect(qa(el, "h2.ir-group").map((h) => h.textContent)).not.toContain(
      "Alumni team"
    );
    qa(el, '[data-id="line-call"]').forEach((a) =>
      expect(a.getAttribute("href")).toMatch(/^tel:\d+$/)
    );
  });

  it("hides the Admissions and Alumni team groups when both numbers are blank", async () => {
    getSupport.mockResolvedValue({
      ...SUPPORT,
      admissionsPhone: "  ",
      alumniTeamPhone: null
    });
    const el = build();
    await flush();
    expect(qa(el, "h2.ir-group").map((h) => h.textContent)).toEqual([
      "Your coordinator",
      "In an emergency"
    ]);
    expect(q(el, '[data-id="line-call"]')).toBeNull();
    expectEmergencyLast(el);
  });

  it("with only an alumni team line, its list is headed Alumni team", async () => {
    getSupport.mockResolvedValue({
      ...SUPPORT,
      admissionsPhone: null,
      alumniTeamPhone: "303-555-0143"
    });
    const el = build();
    await flush();
    expect(qa(el, "h2.ir-group").map((h) => h.textContent)).toEqual([
      "Your coordinator",
      "Alumni team",
      "In an emergency"
    ]);
    expect(q(el, '[data-id="admissions"]')).toBeNull();
    expect(q(el, '[data-id="alumni-team"]')).not.toBeNull();
  });

  it("without a coordinator but with an alumni team line, the team row replaces the fallback card", async () => {
    getSupport.mockResolvedValue({
      ...SUPPORT,
      coordinatorName: null,
      coordinatorPhone: null,
      alumniTeamPhone: "303-555-0143"
    });
    const el = build();
    await flush();
    expect(q(el, '[data-id="coordinator"]')).toBeNull();
    expect(q(el, '[data-id="alumni-team"]')).not.toBeNull();
  });

  it("the call back form has 44px radio pills in labelled groups and a note counter", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    const el = build();
    await flush();
    const groups = qa(el, "fieldset");
    expect(
      groups.map((g) => g.querySelector("legend").textContent.trim())
    ).toEqual(["Who should call you?", "Best time to call"]);
    expect(qa(el, 'input[name="who"]').map((i) => i.value)).toEqual([
      "Coordinator",
      "Alumni team",
      "Admissions"
    ]);
    expect(qa(el, 'input[name="time"]').map((i) => i.value)).toEqual([
      "Morning",
      "Afternoon"
    ]);
    expect(q(el, 'input[name="time"][value="Evening"]')).toBeNull();
    expect(q(el, 'input[name="who"][value="Coordinator"]').checked).toBe(true);
    expect(q(el, 'input[name="time"][value="Morning"]').checked).toBe(true);
    const labels = qa(el, "label.pill");
    expect(labels).toHaveLength(5);
    labels.forEach((l) => {
      // Each pill label points at its radio, so the whole pill is the target.
      const input = q(el, `input[id="${l.getAttribute("for")}"]`);
      expect(input).not.toBeNull();
      expect(input.type).toBe("radio");
    });
    const ta = q(el, '[data-id="note"]');
    expect(ta.getAttribute("maxlength")).toBe("255");
    expect(q(el, '[data-id="counter"]').textContent).toBe(
      "0 of 255 characters"
    );
    await typeNote(el, "Afternoons are best");
    expect(q(el, '[data-id="counter"]').textContent).toBe(
      "19 of 255 characters"
    );
  });

  it("sends the chosen values and shows the confirmation with the 24/7 notice", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    let resolveCall;
    requestCallback.mockReturnValue(
      new Promise((r) => {
        resolveCall = r;
      })
    );
    const el = build();
    await flush();
    pick(el, "who", "Admissions");
    pick(el, "time", "Afternoon");
    await typeNote(el, "x".repeat(600));
    submit(el);
    await flush();
    const button = q(el, '[data-id="send"]');
    expect(button.disabled).toBe(true);
    expect(button.textContent.trim()).toBe("Sending…");
    expect(requestCallback).toHaveBeenCalledWith({
      sessionToken: "sess-1",
      who: "Admissions",
      bestTime: "Afternoon",
      note: "x".repeat(255)
    });
    submit(el);
    await flush();
    expect(requestCallback).toHaveBeenCalledTimes(1);
    resolveCall({ ok: true, error: null, alreadyRequested: false });
    await flush();
    const done = q(el, '[data-id="confirmation"]');
    expect(done.textContent).toContain(
      "Request sent. Someone will reach out during business hours. Need help sooner? Call or text 988."
    );
    expect(done.textContent.replace(/\s+/g, " ")).toContain(
      "We call back Mon–Fri, 8:00 AM–5:00 PM MT."
    );
    expect(done.textContent).not.toMatch(/Requests are read|reads check-ins/);
    expect(q(el, '[data-id="callback-form"]')).toBeNull();
    expect(el.shadowRoot.activeElement).toBe(
      q(el, '[data-id="confirmation-title"]')
    );
  });

  it("says we already have the request when today's limit is reached", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    requestCallback.mockResolvedValue({
      ok: true,
      error: null,
      alreadyRequested: true
    });
    const el = build();
    await flush();
    submit(el);
    await flush();
    const done = q(el, '[data-id="confirmation"]');
    expect(done.textContent).toContain("We already have your request.");
    expect(done.textContent).toContain("Call or text 988");
    expect(q(el, '[data-id="send-error"]')).toBeNull();
  });

  it("a failed send keeps the inputs and shows the plain failure message with 988", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    requestCallback.mockResolvedValue({ ok: false, error: "UNAVAILABLE" });
    const el = build();
    await flush();
    pick(el, "who", "Alumni team");
    await typeNote(el, "please call");
    submit(el);
    await flush();
    const error = q(el, '[data-id="send-error"]');
    expect(error.textContent).toContain("Your request was not sent.");
    expect(error.textContent).toContain("Call or text 988");
    expect(q(el, 'input[name="who"][value="Alumni team"]').checked).toBe(true);
    expect(q(el, '[data-id="note"]').value).toBe("please call");
    expect(q(el, '[data-id="send"]').disabled).toBe(false);
    expect(q(el, '[data-id="send"]').textContent.trim()).toBe("Try again");
    expect(getToken()).toBe("sess-1");
  });

  it.each([
    ["no one to route the request to", { ok: false, error: "NOT_SENT" }],
    [
      "the Task insert failed",
      { ok: false, error: "NOT_SENT", alreadyRequested: false }
    ]
  ])(
    "NOT_SENT (%s) never says Request sent and keeps the inputs",
    async (_label, result) => {
      getSupport.mockResolvedValue({ ...SUPPORT });
      requestCallback.mockResolvedValue(result);
      const el = build();
      await flush();
      pick(el, "who", "Admissions");
      pick(el, "time", "Afternoon");
      await typeNote(el, "please call");
      submit(el);
      await flush();
      expect(q(el, '[data-id="send-error"]').textContent).toBe(
        "Your request was not sent, so no one will call you yet. Please try again later. Need to talk now? Call or text 988."
      );
      expect(q(el, '[data-id="confirmation"]')).toBeNull();
      expect(el.shadowRoot.textContent).not.toContain("Request sent");
      expect(q(el, 'input[name="who"][value="Admissions"]').checked).toBe(true);
      expect(q(el, 'input[name="time"][value="Afternoon"]').checked).toBe(true);
      expect(q(el, '[data-id="note"]').value).toBe("please call");
      expect(q(el, '[data-id="send"]').textContent.trim()).toBe("Try again");
      expect(getToken()).toBe("sess-1");
    }
  );

  it("a network error is a plain failure too", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    requestCallback.mockRejectedValue(new Error("offline"));
    const el = build();
    await flush();
    submit(el);
    await flush();
    expect(q(el, '[data-id="send-error"]').textContent).toContain(
      "Your request was not sent."
    );
  });

  it("SESSION_INVALID while sending shows the expired-link message", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    requestCallback.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    submit(el);
    await flush();
    expect(getToken()).toBeNull();
    const error = q(el, '[data-id="send-error"]');
    expect(error.textContent).toContain(
      "Your request was not sent because your link ran out."
    );
    expect(error.textContent).toContain("Call or text 988");
  });

  it("SESSION_INVALID on load shows the expired message with the emergency section", async () => {
    getSupport.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    expect(getToken()).toBeNull();
    expectEmergencyLast(el);
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link ran out"
    );
    expect(q(el, '[data-id="callback-form"]')).toBeNull();
  });

  it("a temporary load failure keeps the emergency section and offers a retry", async () => {
    getSupport.mockResolvedValueOnce({ ok: false, error: "UNAVAILABLE" });
    const el = build();
    await flush();
    expectEmergencyLast(el);
    getSupport.mockResolvedValueOnce({ ...SUPPORT });
    q(el, '[data-id="retry"]').click();
    await flush();
    expect(q(el, '[data-id="coordinator"]')).not.toBeNull();
  });

  it("without a session shows the emergency section and the expired message; unverified goes to /verify", async () => {
    clearSession();
    const el = build();
    await flush();
    expect(getSupport).not.toHaveBeenCalled();
    expectEmergencyLast(el);
    document.body.removeChild(el);
    setToken("sess-2");
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/verify");
  });
});
