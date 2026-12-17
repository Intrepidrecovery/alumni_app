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

/** No banner; the built-in 988 row is in an "Urgent help" group at the bottom of the page. */
function expectCrisisRowLast(el) {
  expect(q(el, ".ir-help")).toBeNull();
  expect(el.shadowRoot.textContent).not.toContain("Need help now?");
  const groups = qa(el, '[data-id="group"]');
  const last = groups[groups.length - 1];
  expect(last.querySelector("h2").textContent).toBe("Urgent help");
  // Nothing comes after the Urgent help group.
  expect(last.nextElementSibling).toBeNull();
  const row = last.querySelector('[data-id="crisis-988"]');
  expect(row).toBe(last.querySelector("li"));
  const link = row.querySelector("a.ir-row");
  expect(link.getAttribute("href")).toBe("tel:988");
  expect(link.hasAttribute("target")).toBe(false);
  expect(link.textContent).toContain("988 Suicide & Crisis Lifeline");
  // Call only: the row says "Call 988" and offers no text option.
  expect(link.querySelector(".ir-row__desc").textContent).toBe(
    "Call 988, day or night."
  );
  expect(row.querySelector('a[href^="sms:"]')).toBeNull();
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
    expectCrisisRowLast(el);
  });

  it("groups resources as compact list rows, Urgent help last after the built-in 988 row", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    const el = build();
    await flush();
    const groups = qa(el, '[data-id="group"]');
    expect(groups.map((g) => g.querySelector("h2").textContent)).toEqual([
      "Community and meetings",
      "Daily life",
      "Other",
      "Urgent help"
    ]);
    groups.forEach((g) => {
      expect(g.querySelector("h2").className).toContain("ir-group");
      expect(g.querySelector("ul").className).toContain("ir-list");
    });
    const urgentRows = Array.from(groups[3].querySelectorAll("li"));
    expect(urgentRows.map((r) => r.dataset.id)).toEqual([
      "crisis-988",
      "resource"
    ]);
    expect(urgentRows[1].querySelector(".ir-row__title").textContent).toBe(
      "SAMHSA National Helpline"
    );
    expect(urgentRows[1].querySelector(".ir-row__desc").textContent).toContain(
      "Free, confidential"
    );
    expectCrisisRowLast(el);
    // No big cards and no "Open" buttons.
    expect(qa(el, ".ir-card.res")).toHaveLength(0);
    expect(el.shadowRoot.textContent).not.toMatch(/\bOpen\b/);
  });

  it("a published 988 resource is not repeated next to the built-in row", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: [
        {
          key: "r988",
          title: "988 Lifeline",
          description: "Call or text 988.",
          category: "Urgent help",
          url: "https://988lifeline.org",
          phone: "988"
        }
      ]
    });
    const el = build();
    await flush();
    expect(qa(el, 'a[href="tel:988"]')).toHaveLength(1);
    expect(el.shadowRoot.textContent).not.toContain("988 Lifeline");
    // Only urgent help published: the short note shows too.
    expect(q(el, '[data-id="empty"]')).not.toBeNull();
    expectCrisisRowLast(el);
  });

  it("a published 988 resource with a link but no phone is not repeated either", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: [
        {
          key: "r988web",
          title: "Lifeline chat",
          description: "Chat online.",
          category: "Urgent help",
          url: "https://988lifeline.org/chat",
          phone: null
        },
        {
          key: "r988title",
          title: "988 Lifeline",
          description: "Any time.",
          category: "Urgent help",
          url: "https://example.org/help",
          phone: null
        },
        {
          key: "samhsa",
          title: "SAMHSA National Helpline",
          description: "Free and confidential help.",
          category: "Urgent help",
          url: null,
          phone: "1-800-662-4357"
        }
      ]
    });
    const el = build();
    await flush();
    const rows = qa(el, '[data-id="group"]').pop().querySelectorAll("li");
    expect(Array.from(rows).map((r) => r.dataset.id)).toEqual([
      "crisis-988",
      "resource"
    ]);
    expect(el.shadowRoot.textContent).not.toContain("Lifeline chat");
    expect(el.shadowRoot.textContent).not.toContain("988 Lifeline");
  });

  it("descriptions wrap in full instead of being cut to one line", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    const el = build();
    await flush();
    const descs = qa(el, ".ir-row__desc");
    expect(descs.length).toBeGreaterThan(0);
    descs.forEach((d) => expect(d.className).toContain("ir-row__desc--wrap"));
  });

  it("the whole row opens https links in a new tab; phone rows are tel: links", async () => {
    getResources.mockResolvedValue({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    const el = build();
    await flush();
    const byTitle = (t) =>
      qa(el, '[data-id="resource"]').find((r) =>
        r.querySelector(".ir-row__title").textContent.includes(t)
      );
    const samhsa = byTitle("SAMHSA");
    const open = samhsa.querySelector('[data-id="open"]');
    expect(open.tagName).toBe("A");
    expect(open.className).toContain("ir-row");
    expect(open.getAttribute("href")).toBe(RESOURCES[0].url);
    expect(open.getAttribute("target")).toBe("_blank");
    expect(open.getAttribute("rel")).toBe("noopener noreferrer");
    expect(open.textContent).toContain("opens in a new tab");
    // A link and a phone number: a small Call button at the end of the row.
    const call = samhsa.querySelector('[data-id="call"]');
    expect(call.getAttribute("href")).toBe("tel:18006624357");
    expect(call.textContent).toContain("Call");
    expect(call.querySelector(".ir-sr-only").textContent).toContain(
      "SAMHSA National Helpline"
    );
    expect(
      byTitle("Find a meeting").querySelector('[data-id="call"]')
    ).toBeNull();
    // Phone only: the row itself is the tel: link, in the same tab.
    const phoneRow = byTitle("211").querySelector("a.ir-row");
    expect(phoneRow.getAttribute("href")).toBe("tel:211");
    expect(phoneRow.hasAttribute("target")).toBe(false);
    // A non-https link is never rendered: the row shows with nothing to open.
    const odd = byTitle("Odd link");
    expect(odd.querySelector("a")).toBeNull();
    expect(odd.querySelector('[data-id="info"]')).not.toBeNull();
  });

  it("with no published resources still shows the 988 row and a short note", async () => {
    getResources.mockResolvedValue({ ok: true, error: null, resources: [] });
    const el = build();
    await flush();
    expectCrisisRowLast(el);
    // Only the built-in Urgent help group, with the one 988 row.
    expect(qa(el, '[data-id="group"]')).toHaveLength(1);
    expect(qa(el, "li")).toHaveLength(1);
    expect(qa(el, '[data-id="resource"]')).toHaveLength(0);
    expect(q(el, '[data-id="empty"]')).not.toBeNull();
  });

  it("an expired session still shows the 988 row with the expired message", async () => {
    getResources.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    expect(getToken()).toBeNull();
    expectCrisisRowLast(el);
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link ran out"
    );
  });

  it("a temporary failure shows the 988 row and a retry", async () => {
    getResources.mockRejectedValueOnce(new Error("offline"));
    const el = build();
    await flush();
    expect(getToken()).toBe("sess-1");
    expectCrisisRowLast(el);
    getResources.mockResolvedValueOnce({
      ok: true,
      error: null,
      resources: RESOURCES
    });
    q(el, '[data-id="retry"]').click();
    await flush();
    expect(qa(el, '[data-id="resource"]')).toHaveLength(4);
    expectCrisisRowLast(el);
  });

  it("while loading the 988 row is already there", async () => {
    getResources.mockReturnValue(new Promise(() => {}));
    const el = build();
    await flush();
    expect(q(el, '[role="status"]').textContent).toBe("Loading…");
    expectCrisisRowLast(el);
  });

  it("without a session shows the 988 row and the expired message; unverified goes to /verify", async () => {
    clearSession();
    const el = build();
    await flush();
    expect(getResources).not.toHaveBeenCalled();
    expectCrisisRowLast(el);
    document.body.removeChild(el);
    setToken("sess-2");
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/verify");
  });
});
