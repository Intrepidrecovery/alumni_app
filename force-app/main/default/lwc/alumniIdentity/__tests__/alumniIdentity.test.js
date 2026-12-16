import { createElement } from "lwc";
import AlumniIdentity from "c/alumniIdentity";
import confirmIdentity from "@salesforce/apex/AlumniAppController.confirmIdentity";
import { navigate, setToken, isVerified, clearSession } from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.confirmIdentity",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("c/alumniSession", () => ({
  ...jest.requireActual("c/alumniSession"),
  navigate: jest.fn()
}));

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

function setField(el, id, value) {
  const input = el.shadowRoot.querySelector(`[data-id="${id}"]`);
  input.value = value;
  input.dispatchEvent(new CustomEvent("input"));
  input.dispatchEvent(new CustomEvent("change"));
}

function build() {
  const el = createElement("c-alumni-identity", { is: AlumniIdentity });
  document.body.appendChild(el);
  return el;
}

describe("c-alumni-identity", () => {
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

  it("alumniIdentity disables submit until a full date is entered", async () => {
    const el = build();
    await flush();
    const submit = () => el.shadowRoot.querySelector('[data-id="submit"]');
    expect(submit().disabled).toBe(true);
    setField(el, "month", "4");
    await flush();
    expect(submit().disabled).toBe(true);
    setField(el, "day", "12");
    await flush();
    expect(submit().disabled).toBe(true);
    setField(el, "year", "19");
    await flush();
    expect(submit().disabled).toBe(true);
    setField(el, "year", "1990");
    await flush();
    expect(submit().disabled).toBe(false);
    setField(el, "day", "31");
    await flush();
    // 31 April does not exist.
    expect(submit().disabled).toBe(true);
  });

  it("sends an ISO date and shows neutral text on failure", async () => {
    confirmIdentity.mockResolvedValue(false);
    const el = build();
    await flush();
    setField(el, "month", "4");
    setField(el, "day", "2");
    setField(el, "year", "1990");
    await flush();
    el.shadowRoot.querySelector('[data-id="submit"]').click();
    await flush();
    expect(confirmIdentity).toHaveBeenCalledWith({
      sessionToken: "sess-1",
      dob: "1990-04-02"
    });
    const err = el.shadowRoot.querySelector('[data-id="error"]');
    expect(err.textContent).toContain("We couldn't confirm that.");
    ["month", "day", "year"].forEach((id) => {
      const input = el.shadowRoot.querySelector(`[data-id="${id}"]`);
      expect(input.getAttribute("aria-invalid")).toBe("true");
      expect(input.getAttribute("aria-describedby")).toContain(err.id);
    });
    expect(navigate).not.toHaveBeenCalled();
  });

  it("shows the contact-your-coordinator message after five failures", async () => {
    confirmIdentity.mockResolvedValue(false);
    const el = build();
    await flush();
    setField(el, "month", "4");
    setField(el, "day", "2");
    setField(el, "year", "1990");
    await flush();
    for (let i = 0; i < 5; i++) {
      el.shadowRoot.querySelector('[data-id="submit"]').click();
      // eslint-disable-next-line no-await-in-loop
      await flush();
    }
    expect(
      el.shadowRoot.querySelector('[data-id="error"]').textContent
    ).toContain("We couldn't confirm that. Please contact your coordinator.");
    expect(el.shadowRoot.querySelector('[data-id="submit"]').disabled).toBe(
      true
    );
  });

  it("goes to first-run after success when first run is pending", async () => {
    window.sessionStorage.setItem("intrepidConnect.needsFirstRun", "1");
    confirmIdentity.mockResolvedValue(true);
    const el = build();
    await flush();
    setField(el, "month", "12");
    setField(el, "day", "1");
    setField(el, "year", "1985");
    await flush();
    el.shadowRoot.querySelector('[data-id="submit"]').click();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/welcome");
    expect(isVerified()).toBe(true);
  });
});
