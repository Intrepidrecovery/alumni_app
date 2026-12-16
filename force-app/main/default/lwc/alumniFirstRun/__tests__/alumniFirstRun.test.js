import { createElement } from "lwc";
import AlumniFirstRun from "c/alumniFirstRun";
import completeFirstRun from "@salesforce/apex/AlumniAppController.completeFirstRun";
import { navigate, setToken, clearSession } from "c/alumniSession";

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
  });
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("requires consent and sends date and reminder preference", async () => {
    completeFirstRun.mockResolvedValue(true);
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
    completeFirstRun.mockResolvedValue(false);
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
});
