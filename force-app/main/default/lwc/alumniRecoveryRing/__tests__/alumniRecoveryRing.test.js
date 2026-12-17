import { createElement } from "lwc";
import AlumniRecoveryRing from "c/alumniRecoveryRing";

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const CIRCUMFERENCE = 2 * Math.PI * 52;

async function build(props) {
  const el = createElement("c-alumni-recovery-ring", {
    is: AlumniRecoveryRing
  });
  Object.assign(el, props);
  document.body.appendChild(el);
  await flush();
  return el;
}
const q = (el, sel) => el.shadowRoot.querySelector(sel);
const text = (node) => node.textContent.replace(/\s+/g, " ").trim();

describe("c-alumni-recovery-ring", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("shows days and the next milestone with a full-sentence label", async () => {
    const el = await build({
      daysSober: 100,
      daysToNextMilestone: 80,
      nextMilestoneLabel: "6 months"
    });
    const card = q(el, '[data-id="recovery"]');
    expect(card.classList.contains("ir-stat")).toBe(true);
    expect(q(el, "h2").textContent).toBe("Recovery");
    expect(q(el, '[data-id="days"]').textContent).toBe("100");
    expect(q(el, '[data-id="unit"]').textContent).toBe("days");
    expect(text(q(el, '[data-id="milestone"]'))).toBe("80 days to 6 months");
    const svg = q(el, "svg");
    expect(svg.getAttribute("role")).toBe("img");
    expect(svg.getAttribute("aria-label")).toBe(
      "100 days in recovery. 80 days until your 6 months milestone."
    );
    expect(q(el, ".ir-stat__center").getAttribute("aria-hidden")).toBe("true");
  });

  it("fills the ring toward the next milestone", async () => {
    const el = await build({
      daysSober: 87,
      daysToNextMilestone: 3,
      nextMilestoneLabel: "90-day"
    });
    const fill = q(el, ".ir-stat__fill");
    expect(Number(fill.getAttribute("stroke-dasharray"))).toBeCloseTo(
      CIRCUMFERENCE,
      1
    );
    expect(Number(fill.getAttribute("stroke-dashoffset"))).toBeCloseTo(
      CIRCUMFERENCE * (1 - 87 / 90),
      1
    );
    // "90-day" reads as "90 days" in the short caption, but the label keeps the milestone name.
    expect(text(q(el, '[data-id="milestone"]'))).toBe("3 days to 90 days");
    expect(q(el, "svg").getAttribute("aria-label")).toBe(
      "87 days in recovery. 3 days until your 90-day milestone."
    );
  });

  it("uses singular words for 1 day and hides the fill at day 0", async () => {
    const one = await build({
      daysSober: 1,
      daysToNextMilestone: 29,
      nextMilestoneLabel: "30-day"
    });
    expect(q(one, '[data-id="unit"]').textContent).toBe("day");
    expect(q(one, "svg").getAttribute("aria-label")).toBe(
      "1 day in recovery. 29 days until your 30-day milestone."
    );
    const zero = await build({
      daysSober: 0,
      daysToNextMilestone: 30,
      nextMilestoneLabel: "30-day"
    });
    expect(q(zero, '[data-id="days"]').textContent).toBe("0");
    expect(
      q(zero, ".ir-stat__fill").classList.contains("ir-stat__fill--empty")
    ).toBe(true);
  });

  it("leaves the caption out when there is no milestone", async () => {
    const el = await build({ daysSober: 12 });
    expect(q(el, '[data-id="milestone"]')).toBeNull();
    expect(q(el, "svg").getAttribute("aria-label")).toBe(
      "12 days in recovery."
    );
  });

  it("renders nothing when days sober is missing", async () => {
    const el = await build({});
    expect(el.shadowRoot.childNodes.length).toBe(0);
    const nulls = await build({ daysSober: null });
    expect(q(nulls, '[data-id="recovery"]')).toBeNull();
  });
});
