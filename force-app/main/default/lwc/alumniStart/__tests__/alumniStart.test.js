import { createElement } from "lwc";
import AlumniStart from "c/alumniStart";
import redeemLink from "@salesforce/apex/AlumniAppController.redeemLink";
import {
  navigate,
  getToken,
  setToken,
  setVerified,
  isVerified,
  clearSession
} from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.redeemLink",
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
  const el = createElement("c-alumni-start", { is: AlumniStart });
  document.body.appendChild(el);
  return el;
}

describe("c-alumni-start", () => {
  beforeEach(() => {
    window.sessionStorage.clear();
    clearSession();
    window.history.replaceState(null, "", "/connect/start#t=abc123");
  });
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("alumniStart shows link expired message when redeemLink resolves ok:false", async () => {
    redeemLink.mockResolvedValue({ ok: false, error: "LINK_INVALID" });
    const el = build();
    await flush();
    const msg = el.shadowRoot.querySelector('[data-id="message"]');
    expect(msg.textContent).toContain(
      "This link has expired or isn't valid. Please ask your coordinator for a new one."
    );
    expect(navigate).not.toHaveBeenCalled();
    expect(getToken()).toBeNull();
  });

  it("alumniStart removes the fragment from the address bar before calling redeemLink", async () => {
    let hashAtCall;
    redeemLink.mockImplementation(() => {
      hashAtCall = window.location.hash;
      return Promise.resolve({
        ok: true,
        sessionToken: "sess-1",
        needsIdentity: true,
        needsFirstRun: true
      });
    });
    build();
    await flush();
    expect(redeemLink).toHaveBeenCalledWith({ token: "abc123" });
    expect(hashAtCall).toBe("");
    expect(window.location.href).not.toContain("abc123");
    expect(getToken()).toBe("sess-1");
    expect(navigate).toHaveBeenCalledWith("/verify");
  });

  it("shows the expired message without calling Apex when there is no token", async () => {
    window.history.replaceState(null, "", "/connect/start");
    const el = build();
    await flush();
    expect(redeemLink).not.toHaveBeenCalled();
    expect(
      el.shadowRoot.querySelector('[data-id="message"]').textContent
    ).toContain("This link has expired or isn't valid.");
  });

  it("alumniStart shows the neutral try-again message when redeemLink throws", async () => {
    redeemLink.mockRejectedValue(new Error("network"));
    const el = build();
    await flush();
    expect(window.location.href).not.toContain("abc123");
    const msg = el.shadowRoot.querySelector('[data-id="message"]').textContent;
    expect(msg).toContain("Something went wrong on our side. Please try again");
    expect(msg).not.toContain("expired");
    expect(navigate).not.toHaveBeenCalled();
  });

  it("back to /start with an unverified session goes to /verify and keeps the session", async () => {
    window.history.replaceState(null, "", "/connect/start");
    setToken("sess-1");
    build();
    await flush();
    expect(redeemLink).not.toHaveBeenCalled();
    expect(navigate).toHaveBeenCalledWith("/verify");
    expect(getToken()).toBe("sess-1");
  });

  it("back to /start with a verified session goes to home", async () => {
    window.history.replaceState(null, "", "/connect/start");
    setToken("sess-1");
    setVerified(true);
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/home");
  });

  it("a redeemed link starts unverified", async () => {
    redeemLink.mockResolvedValue({
      ok: true,
      sessionToken: "sess-2",
      needsIdentity: true,
      needsFirstRun: false
    });
    build();
    await flush();
    expect(isVerified()).toBe(false);
  });
});
