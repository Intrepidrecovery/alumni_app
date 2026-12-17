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
  expect(crisis.className).toContain("ir-help");
  expect(crisis.textContent).toContain("Need help now?");
  expect(crisis.textContent).toContain("any time");
  const call = crisis.querySelector('a[href="tel:988"]');
  const text = crisis.querySelector('a[href="sms:988"]');
  const nine = crisis.querySelector('a[href="tel:911"]');
  expect(call.textContent).toContain("Call 988");
  expect(text.textContent).toContain("text 988");
  expect(nine.textContent).toBe("911");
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

  it("groups resources as compact list rows under headings in the order given", async () => {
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
    groups.forEach((g) => {
      expect(g.querySelector("h2").className).toContain("ir-group");
      expect(g.querySelector("ul").className).toContain("ir-list");
    });
    const first = groups[0].querySelector('[data-id="resource"]');
    expect(first.querySelector(".ir-row__title").textContent).toBe(
      "SAMHSA National Helpline"
    );
    expect(first.querySelector(".ir-row__desc").textContent).toContain(
      "Free, confidential"
    );
    // No big cards and no "Open" buttons.
    expect(qa(el, ".ir-card.res")).toHaveLength(0);
    expect(el.shadowRoot.textContent).not.toMatch(/\bOpen\b/);
  });

  it("the whole row opens https links in a new tab; phone rows are tel: links", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    const el = build();
    await flush();
    const rows = qa(el, '[data-id="resource"]');
    const open = rows[0].querySelector('[data-id="open"]');
    expect(open.tagName).toBe("A");
    expect(open.className).toContain("ir-row");
    expect(open.getAttribute("href")).toBe(RESOURCES[0].url);
    expect(open.getAttribute("target")).toBe("_blank");
    expect(open.getAttribute("rel")).toBe("noopener noreferrer");
    expect(open.textContent).toContain("SAMHSA National Helpline");
    expect(open.textContent).toContain("opens in a new tab");
    // A link and a phone number: a small Call button at the end of the row.
    const call = rows[0].querySelector('[data-id="call"]');
    expect(call.getAttribute("href")).toBe("tel:18006624357");
    expect(call.textContent).toContain("Call");
    expect(call.querySelector(".ir-sr-only").textContent).toContain(
      "SAMHSA National Helpline"
    );
    expect(rows[1].querySelector('[data-id="call"]')).toBeNull();
    // Phone only: the row itself is the tel: link, in the same tab.
    expect(rows[2].querySelector('[data-id="open"]')).toBeNull();
    const phoneRow = rows[2].querySelector("a.ir-row");
    expect(phoneRow.getAttribute("href")).toBe("tel:211");
    expect(phoneRow.hasAttribute("target")).toBe(false);
    // A non-https link is never rendered: the row shows with nothing to open.
    expect(rows[3].querySelector("a")).toBeNull();
    expect(rows[3].querySelector('[data-id="info"]').textContent).toContain(
      "Odd link"
    );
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
      "This link ran out"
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
