import { createElement } from "lwc";
import AlumniFirstRun from "c/alumniFirstRun";
import completeFirstRun from "@salesforce/apex/AlumniAppController.completeFirstRun";
import {
  navigate,
  setToken,
  getToken,
  setVerified,
  clearSession
} from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.completeFirstRun",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("c/alumniSession", () => ({
  ...jest.requireActual("c/alumniSession"),
  navigate: jest.fn()
}));

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

describe("c-alumni-first-run", () => {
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

  it("states every consent fact: private, who can see check-ins, why, and stopping any time", async () => {
    const el = createElement("c-alumni-first-run", { is: AlumniFirstRun });
    document.body.appendChild(el);
    await flush();
    const text = el.shadowRoot
      .querySelector('[data-id="consent-text"]')
      .textContent.replace(/\s+/g, " ")
      .trim();
    expect(text).toBe(
      "Intrepid Connect keeps your check-ins private. Only your alumni coordinator and the Intrepid Recovery alumni team can see them. They see them so they can support you. You can stop using the app at any time."
    );
    expect(el.shadowRoot.querySelector(".check label").textContent.trim()).toBe(
      "I understand and agree to share my check-ins with the alumni team."
    );
  });

  it("requires consent and sends date and reminder preference", async () => {
    completeFirstRun.mockResolvedValue({ ok: true, error: null });
    const el = createElement("c-alumni-first-run", { is: AlumniFirstRun });
    document.body.appendChild(el);
    await flush();
    const submit = () => el.shadowRoot.querySelector('[data-id="submit"]');
    expect(submit().disabled).toBe(true);
    el.shadowRoot.querySelector('[data-id="consent"]').click();
    await flush();
    expect(submit().disabled).toBe(false);
    const date = el.shadowRoot.querySelector('[data-id="sobriety-date"]');
    date.value = "2024-10-05";
    date.dispatchEvent(new CustomEvent("change"));
    el.shadowRoot.querySelector('input[value="Text"]').click();
    await flush();
    submit().click();
    await flush();
    expect(completeFirstRun).toHaveBeenCalledWith({
      sessionToken: "sess-1",
      sobrietyDate: "2024-10-05",
      consent: true,
      reminderPref: "Text"
    });
    expect(navigate).toHaveBeenCalledWith("/home");
  });

  it("links the save error to the date input", async () => {
    completeFirstRun.mockResolvedValue({ ok: false, error: "UNAVAILABLE" });
    const el = createElement("c-alumni-first-run", { is: AlumniFirstRun });
    document.body.appendChild(el);
    await flush();
    el.shadowRoot.querySelector('[data-id="consent"]').click();
    await flush();
    el.shadowRoot.querySelector('[data-id="submit"]').click();
    await flush();
    const err = el.shadowRoot.querySelector('[data-id="error"]');
    const date = el.shadowRoot.querySelector('[data-id="sobriety-date"]');
    expect(date.getAttribute("aria-invalid")).toBe("true");
    expect(date.getAttribute("aria-describedby")).toContain(err.id);
  });

  it("sends an unverified session to /verify without calling Apex", async () => {
    clearSession();
    setToken("sess-1");
    const el = createElement("c-alumni-first-run", { is: AlumniFirstRun });
    document.body.appendChild(el);
    await flush();
    expect(navigate).toHaveBeenCalledWith("/verify");
    expect(completeFirstRun).not.toHaveBeenCalled();
    expect(getToken()).toBe("sess-1");
  });

  it("shows the expired-link message and clears the session on SESSION_INVALID", async () => {
    completeFirstRun.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = createElement("c-alumni-first-run", { is: AlumniFirstRun });
    document.body.appendChild(el);
    await flush();
    el.shadowRoot.querySelector('[data-id="consent"]').click();
    await flush();
    el.shadowRoot.querySelector('[data-id="submit"]').click();
    await flush();
    expect(
      el.shadowRoot.querySelector('[data-id="message"]').textContent
    ).toContain("This link ran out or doesn't work.");
    expect(getToken()).toBeNull();
    expect(navigate).not.toHaveBeenCalled();
  });
});
