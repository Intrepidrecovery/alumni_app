import { createElement } from "lwc";
import AlumniCheckInRing from "c/alumniCheckInRing";

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const CIRCUMFERENCE = 2 * Math.PI * 52;

async function build(props) {
  const el = createElement("c-alumni-check-in-ring", { is: AlumniCheckInRing });
  Object.assign(el, props);
  document.body.appendChild(el);
  await flush();
  return el;
}
const q = (el, sel) => el.shadowRoot.querySelector(sel);

describe("c-alumni-check-in-ring", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("shows the count, window and streak with a full-sentence label", async () => {
    const el = await build({ completed: 12, windowDays: 30, streak: 3 });
    const card = q(el, '[data-id="kpi"]');
    expect(card.classList.contains("ir-stat")).toBe(true);
    expect(q(el, "h2").textContent).toBe("Check-ins");
    expect(card.getAttribute("aria-labelledby")).toBe(q(el, "h2").id);
    expect(q(el, '[data-id="count"]').textContent).toBe("12");
    expect(q(el, '[data-id="unit"]').textContent).toBe("of 30");
    expect(
      q(el, '[data-id="streak"]').textContent.replace(/\s+/g, " ").trim()
    ).toBe("3-day streak");
    // The streak replaces the encouraging note in the compact card.
    expect(q(el, '[data-id="note"]')).toBeNull();
    const svg = q(el, "svg");
    expect(svg.getAttribute("role")).toBe("img");
    expect(svg.getAttribute("aria-label")).toBe(
      "12 of the last 30 days checked in. 3-day streak."
    );
  });

  it("fills the ring in proportion to completed days", async () => {
    const el = await build({ completed: 12, windowDays: 30, streak: 3 });
    const fill = q(el, ".ir-stat__fill");
    expect(Number(fill.getAttribute("stroke-dasharray"))).toBeCloseTo(
      CIRCUMFERENCE,
      1
    );
    expect(Number(fill.getAttribute("stroke-dashoffset"))).toBeCloseTo(
      CIRCUMFERENCE * (1 - 12 / 30),
      1
    );
  });

  it("caps the fill at a full ring and never goes negative", async () => {
    const full = await build({ completed: 45, windowDays: 30, streak: 45 });
    expect(
      Number(q(full, ".ir-stat__fill").getAttribute("stroke-dashoffset"))
    ).toBeCloseTo(0, 1);
    expect(q(full, '[data-id="count"]').textContent).toBe("30");
  });

  it("hides the streak line below 2 days and leaves it out of the label", async () => {
    const el = await build({ completed: 5, windowDays: 30, streak: 1 });
    expect(q(el, '[data-id="streak"]')).toBeNull();
    expect(q(el, '[data-id="note"]').textContent).toBe("Every check-in counts");
    expect(q(el, "svg").getAttribute("aria-label")).toBe(
      "5 of the last 30 days checked in."
    );
  });

  it("shows an empty ring with encouraging words at 0", async () => {
    const el = await build({ completed: 0, windowDays: 30, streak: 0 });
    expect(q(el, '[data-id="count"]').textContent).toBe("0");
    const fill = q(el, ".ir-stat__fill");
    expect(fill.classList.contains("ir-stat__fill--empty")).toBe(true);
    expect(Number(fill.getAttribute("stroke-dashoffset"))).toBeCloseTo(
      CIRCUMFERENCE,
      1
    );
    expect(q(el, '[data-id="streak"]')).toBeNull();
    const text = q(el, '[data-id="kpi"]').textContent.toLowerCase();
    expect(text).toContain("start");
    ["missed", "fail", "only", "should"].forEach((w) =>
      expect(text).not.toContain(w)
    );
    expect(q(el, "svg").getAttribute("aria-label")).toBe(
      "0 of the last 30 days checked in."
    );
  });

  it("defaults the window to 30 days when it is missing", async () => {
    const el = await build({ completed: 4, streak: 0 });
    expect(q(el, '[data-id="unit"]').textContent).toBe("of 30");
  });

  it("is the compact size: ring centre hidden from assistive tech, label on the svg", async () => {
    const el = await build({ completed: 3, windowDays: 30, streak: 3 });
    expect(q(el, ".ir-stat__ring")).not.toBeNull();
    expect(q(el, ".ir-stat__center").getAttribute("aria-hidden")).toBe("true");
    expect(q(el, '[data-id="streak"]').getAttribute("aria-hidden")).toBe(
      "true"
    );
    expect(q(el, "svg").getAttribute("aria-label")).toBe(
      "3 of the last 30 days checked in. 3-day streak."
    );
  });

  it("renders nothing when the stats are missing", async () => {
    const el = await build({});
    expect(el.shadowRoot.childNodes.length).toBe(0);
    const nulls = await build({
      completed: null,
      windowDays: null,
      streak: null
    });
    expect(q(nulls, '[data-id="kpi"]')).toBeNull();
  });
});
