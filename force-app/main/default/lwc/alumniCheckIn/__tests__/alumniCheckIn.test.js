import { createElement } from "lwc";
import AlumniCheckIn from "c/alumniCheckIn";
import submitCheckIn from "@salesforce/apex/AlumniAppController.submitCheckIn";
import { setToken, clearSession } from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.submitCheckIn",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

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
    expect(q(el, 'a[href="tel:988"]')).not.toBeNull();
    expect(q(el, 'a[href="sms:988"]')).not.toBeNull();
    expect(q(el, 'a[href="tel:911"]')).not.toBeNull();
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
});
