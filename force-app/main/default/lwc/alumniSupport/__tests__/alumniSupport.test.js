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

function expectSupportPanelFirst(el) {
  const panel = q(el, '[data-id="support"]');
  expect(panel).not.toBeNull();
  expect(q(el, ".ir-page").querySelector("section")).toBe(panel);
  expect(panel.className).toContain("ir-help");
  expect(panel.textContent).toContain("Need help now?");
  expect(panel.textContent.replace(/\s+/g, " ")).toContain(
    "Call or text 988, any time. In danger now? Call 911."
  );
  expect(panel.querySelector('a[href="tel:988"]').textContent).toBe("Call 988");
  expect(panel.querySelector('a[href="sms:988"]').textContent).toBe("text 988");
  expect(panel.querySelector('a[href="tel:911"]').textContent).toBe("911");
  // The 24/7 notice sits right under the help banner.
  const notice = q(el, '[data-id="notice"]');
  expect(panel.nextElementSibling).toBe(notice);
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

  it("uses the shell with the Support tab active and the 988 panel first", async () => {
    getSupport.mockResolvedValue({ ...SUPPORT });
    const el = build();
    await flush();
    expect(q(el, "c-alumni-shell").active).toBe("support");
    expect(getSupport).toHaveBeenCalledWith({ sessionToken: "sess-1" });
    expect(q(el, "h1").textContent).toBe("Support");
    expectSupportPanelFirst(el);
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
      "Request sent. We will call you back during business hours. Need help sooner? Call or text 988."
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

  it("SESSION_INVALID on load shows the expired message under the 988 panel", async () => {
    getSupport.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    expect(getToken()).toBeNull();
    expectSupportPanelFirst(el);
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link ran out"
    );
    expect(q(el, '[data-id="callback-form"]')).toBeNull();
  });

  it("a temporary load failure keeps the 988 panel and offers a retry", async () => {
    getSupport.mockResolvedValueOnce({ ok: false, error: "UNAVAILABLE" });
    const el = build();
    await flush();
    expectSupportPanelFirst(el);
    getSupport.mockResolvedValueOnce({ ...SUPPORT });
    q(el, '[data-id="retry"]').click();
    await flush();
    expect(q(el, '[data-id="coordinator"]')).not.toBeNull();
  });

  it("without a session shows the 988 panel and the expired message; unverified goes to /verify", async () => {
    clearSession();
    const el = build();
    await flush();
    expect(getSupport).not.toHaveBeenCalled();
    expectSupportPanelFirst(el);
    document.body.removeChild(el);
    setToken("sess-2");
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/verify");
  });
});
