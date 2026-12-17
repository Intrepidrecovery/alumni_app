import { createElement } from "lwc";
import AlumniShell from "c/alumniShell";

function build(props = {}) {
  const el = createElement("c-alumni-shell", { is: AlumniShell });
  Object.assign(el, props);
  document.body.appendChild(el);
  return el;
}

describe("c-alumni-shell", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("alumniShell renders six tabs with the active one marked", async () => {
    const el = build({ active: "checkin" });
    await Promise.resolve();
    const tabs = el.shadowRoot.querySelectorAll(
      'nav[aria-label="Primary mobile"] a'
    );
    expect(tabs).toHaveLength(6);
    expect(Array.from(tabs).map((t) => t.textContent.trim())).toEqual([
      "Home",
      "Recovery",
      "Check-in",
      "Events",
      "Resources",
      "Support"
    ]);
    const current = el.shadowRoot.querySelectorAll(
      'nav[aria-label="Primary mobile"] [aria-current="page"]'
    );
    expect(current).toHaveLength(1);
    expect(current[0].textContent.trim()).toBe("Check-in");
  });

  it("every tab is an enabled link to its page", async () => {
    const el = build({ active: "home" });
    await Promise.resolve();
    const expected = {
      home: "/connect/home",
      recovery: "/connect/recovery",
      checkin: "/connect/check-in",
      events: "/connect/events",
      resources: "/connect/resources",
      support: "/connect/support"
    };
    ["Primary", "Primary mobile"].forEach((nav) => {
      Object.entries(expected).forEach(([key, href]) => {
        const t = el.shadowRoot.querySelector(
          `nav[aria-label="${nav}"] [data-tab="${key}"]`
        );
        expect(t.getAttribute("href")).toBe(href);
        expect(t.hasAttribute("aria-disabled")).toBe(false);
        expect(t.hasAttribute("tabindex")).toBe(false);
        expect(t.className).not.toContain("tab--disabled");
      });
    });
  });

  it.each(["recovery", "events", "resources", "support"])(
    "marks the %s tab as the current page",
    async (key) => {
      const el = build({ active: key });
      await Promise.resolve();
      const current = el.shadowRoot.querySelectorAll(
        'nav[aria-label="Primary mobile"] [aria-current="page"]'
      );
      expect(current).toHaveLength(1);
      expect(current[0].dataset.tab).toBe(key);
      expect(current[0].className).toContain("tab--active");
    }
  );

  it("alumniShell exposes a default slot", async () => {
    const el = createElement("c-alumni-shell", { is: AlumniShell });
    const child = document.createElement("p");
    child.textContent = "page content";
    el.appendChild(child);
    document.body.appendChild(el);
    await Promise.resolve();
    // Default (unnamed) slot inside <main>; page content is projected here.
    const slot = el.shadowRoot.querySelector("main slot");
    expect(slot).not.toBeNull();
    expect(slot.hasAttribute("name")).toBe(false);
  });

  it("alumniShell tab links are absolute site paths", async () => {
    const el = build({ active: "home" });
    await Promise.resolve();
    ["Primary", "Primary mobile"].forEach((nav) => {
      const home = el.shadowRoot.querySelector(
        `nav[aria-label="${nav}"] [data-tab="home"]`
      );
      const checkin = el.shadowRoot.querySelector(
        `nav[aria-label="${nav}"] [data-tab="checkin"]`
      );
      expect(home.getAttribute("href")).toBe("/connect/home");
      expect(checkin.getAttribute("href")).toBe("/connect/check-in");
    });
  });

  it("alumniShell hides the tabs for the sign-in screens", async () => {
    const el = build({ variant: "auth" });
    await Promise.resolve();
    expect(el.shadowRoot.querySelectorAll("nav")).toHaveLength(0);
  });
});
