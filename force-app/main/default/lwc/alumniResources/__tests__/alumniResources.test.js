import { createElement } from "lwc";
import AlumniResources from "c/alumniResources";
import getResources from "@salesforce/apex/AlumniAppController.getResources";
import {
  navigate,
  setToken,
  getToken,
  setVerified,
  clearSession
} from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.getResources",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("c/alumniSession", () => ({
  ...jest.requireActual("c/alumniSession"),
  navigate: jest.fn()
}));

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

const RESOURCES = [
  {
    key: "resource-0",
    title: "SAMHSA National Helpline",
    description: "Free, confidential, 24/7 treatment referral.",
    category: "Urgent help",
    url: "https://www.samhsa.gov/find-help/helplines/national-helpline",
    phone: "1-800-662-4357"
  },
  {
    key: "resource-1",
    title: "Find a meeting",
    description: "Search in-person and online meetings.",
    category: "Community and meetings",
    url: "https://example.org/meetings",
    phone: null
  },
  {
    key: "resource-2",
    title: "211",
    description: "Local help with housing, food and bills.",
    category: "Daily life",
    url: null,
    phone: "211"
  },
  {
    key: "resource-3",
    title: "Odd link",
    description: null,
    category: "Other",
    url: ["javascript", ":alert(1)"].join(""),
    phone: null
  }
];

const q = (el, sel) => el.shadowRoot.querySelector(sel);
const qa = (el, sel) => Array.from(el.shadowRoot.querySelectorAll(sel));

function build() {
  const el = createElement("c-alumni-resources", { is: AlumniResources });
  document.body.appendChild(el);
  return el;
}

function expectCrisisCardFirst(el) {
  const page = q(el, ".ir-page");
  const crisis = q(el, '[data-id="crisis"]');
  expect(crisis).not.toBeNull();
  // Directly after the page header (or first when there is no header).
  const firstCard = page.querySelector("section");
  expect(firstCard).toBe(crisis);
  expect(crisis.className).toContain("support");
  expect(crisis.textContent).toContain("Need help right now?");
  const call = crisis.querySelector('a[href="tel:988"]');
  const text = crisis.querySelector('a[href="sms:988"]');
  const nine = crisis.querySelector('a[href="tel:911"]');
  expect(call.textContent).toContain("Call 988");
  expect(text.textContent).toContain("Text 988");
  expect(nine).not.toBeNull();
}

describe("c-alumni-resources", () => {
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

  it("uses the shell with the Resources tab active and calls getResources with the token only", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    const el = build();
    await flush();
    expect(q(el, "c-alumni-shell").active).toBe("resources");
    expect(getResources).toHaveBeenCalledWith({ sessionToken: "sess-1" });
    expect(q(el, "h1").textContent).toBe("Resources");
    expectCrisisCardFirst(el);
  });

  it("groups resources under headings in the order given, urgent help in the support style", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    const el = build();
    await flush();
    const groups = qa(el, '[data-id="group"]');
    expect(groups.map((g) => g.querySelector("h2").textContent)).toEqual([
      "Urgent help",
      "Community and meetings",
      "Daily life",
      "Other"
    ]);
    const urgent = groups[0].querySelector('[data-id="resource"]');
    expect(urgent.className).toContain("res--urgent");
    const normal = groups[1].querySelector('[data-id="resource"]');
    expect(normal.className).not.toContain("res--urgent");
    expect(urgent.querySelector("h3").textContent).toBe(
      "SAMHSA National Helpline"
    );
    expect(urgent.textContent).toContain("Free, confidential");
  });

  it("Open opens https links in a new tab; Call uses a tel: link", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    const el = build();
    await flush();
    const cards = qa(el, '[data-id="resource"]');
    const open = cards[0].querySelector('[data-id="open"]');
    expect(open.getAttribute("href")).toBe(RESOURCES[0].url);
    expect(open.getAttribute("target")).toBe("_blank");
    expect(open.getAttribute("rel")).toBe("noopener noreferrer");
    expect(open.textContent).toContain("Open");
    expect(open.textContent).toContain("opens in a new tab");
    const call = cards[0].querySelector('[data-id="call"]');
    expect(call.getAttribute("href")).toBe("tel:18006624357");
    expect(call.textContent).toContain("Call");
    expect(cards[1].querySelector('[data-id="call"]')).toBeNull();
    expect(cards[2].querySelector('[data-id="open"]')).toBeNull();
    expect(
      cards[2].querySelector('[data-id="call"]').getAttribute("href")
    ).toBe("tel:211");
    // A non-https link is never rendered.
    expect(cards[3].querySelector('[data-id="open"]')).toBeNull();
  });

  it("with no published resources still shows the crisis card and a short note", async () => {
    getResources.mockResolvedValue({ ok: true, error: null, resources: [] });
    const el = build();
    await flush();
    expectCrisisCardFirst(el);
    expect(qa(el, '[data-id="group"]')).toHaveLength(0);
    expect(q(el, '[data-id="empty"]')).not.toBeNull();
  });

  it("an expired session still shows the crisis card with the expired message", async () => {
    getResources.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    expect(getToken()).toBeNull();
    expectCrisisCardFirst(el);
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link has expired"
    );
  });

  it("a temporary failure shows the crisis card and a retry", async () => {
    getResources.mockRejectedValueOnce(new Error("offline"));
    const el = build();
    await flush();
    expect(getToken()).toBe("sess-1");
    expectCrisisCardFirst(el);
    getResources.mockResolvedValueOnce({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    q(el, '[data-id="retry"]').click();
    await flush();
    expect(qa(el, '[data-id="resource"]')).toHaveLength(4);
  });

  it("while loading the crisis card is already there", async () => {
    getResources.mockReturnValue(new Promise(() => {}));
    const el = build();
    await flush();
    expect(q(el, '[role="status"]').textContent).toBe("Loading…");
    expectCrisisCardFirst(el);
  });

  it("without a session shows the crisis card and the expired message; unverified goes to /verify", async () => {
    clearSession();
    const el = build();
    await flush();
    expect(getResources).not.toHaveBeenCalled();
    expectCrisisCardFirst(el);
    document.body.removeChild(el);
    setToken("sess-2");
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/verify");
  });
});
