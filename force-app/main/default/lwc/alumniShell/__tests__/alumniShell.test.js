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

  it("disabled tabs are not focusable", async () => {
    const el = build({ active: "home" });
    await Promise.resolve();
    ["recovery", "events", "resources", "support"].forEach((key) => {
      const t = el.shadowRoot.querySelector(
        `nav[aria-label="Primary mobile"] [data-tab="${key}"]`
      );
      expect(t.getAttribute("aria-disabled")).toBe("true");
      expect(t.getAttribute("tabindex")).toBe("-1");
      expect(t.getAttribute("title")).toBe("Coming soon");
      expect(t.hasAttribute("href")).toBe(false);
    });
    const home = el.shadowRoot.querySelector(
      'nav[aria-label="Primary mobile"] [data-tab="home"]'
    );
    expect(home.getAttribute("href")).toBeTruthy();
  });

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
});
