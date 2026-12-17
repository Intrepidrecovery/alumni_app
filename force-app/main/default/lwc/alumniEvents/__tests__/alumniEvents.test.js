import { createElement } from "lwc";
import AlumniEvents from "c/alumniEvents";
import getEvents from "@salesforce/apex/AlumniAppController.getEvents";
import {
  navigate,
  setToken,
  getToken,
  setVerified,
  clearSession
} from "c/alumniSession";

jest.mock(
  "@salesforce/apex/AlumniAppController.getEvents",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock("c/alumniSession", () => ({
  ...jest.requireActual("c/alumniSession"),
  navigate: jest.fn()
}));

// eslint-disable-next-line @lwc/lwc/no-async-operation
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));

const EVENTS = [
  {
    key: "event-0",
    title: "Alumni coffee meet-up",
    startAt: "2026-12-19T17:00:00.000Z",
    endAt: "2026-12-19T18:30:00.000Z",
    location: "Denver, CO",
    category: "Social",
    description: "Coffee and conversation.\nAll alumni welcome.",
    link: "https://example.org/coffee"
  },
  {
    key: "event-1",
    title: "Holiday support circle",
    startAt: "2026-12-23T01:30:00.000Z",
    endAt: null,
    location: "Online",
    category: "Meeting",
    description: null,
    link: null
  },
  {
    key: "event-2",
    title: "New year, new routines",
    startAt: "2027-01-04T21:00:00.000Z",
    endAt: null,
    location: null,
    category: "Workshop",
    description: "<b>Plain</b> text only",
    link: null
  }
];

const q = (el, sel) => el.shadowRoot.querySelector(sel);
const qa = (el, sel) => Array.from(el.shadowRoot.querySelectorAll(sel));

function build() {
  const el = createElement("c-alumni-events", { is: AlumniEvents });
  document.body.appendChild(el);
  return el;
}

function timeText(iso, withZone) {
  return new Date(iso).toLocaleTimeString(undefined, {
    hour: "numeric",
    minute: "2-digit",
    ...(withZone ? { timeZoneName: "short" } : {})
  });
}

describe("c-alumni-events", () => {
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

  it("uses the shell with the Events tab active and calls getEvents with the token only", async () => {
    getEvents.mockResolvedValue({ ok: true, error: null, events: EVENTS });
    const el = build();
    await flush();
    expect(q(el, "c-alumni-shell").active).toBe("events");
    expect(getEvents).toHaveBeenCalledWith({ sessionToken: "sess-1" });
    expect(q(el, "h1").textContent).toBe("Events");
  });

  it("renders a card per event with a date block, title and a time line labelled with the zone", async () => {
    getEvents.mockResolvedValue({ ok: true, error: null, events: EVENTS });
    const el = build();
    await flush();
    const cards = qa(el, '[data-id="event"]');
    expect(cards).toHaveLength(3);
    const first = cards[0];
    const start = new Date(EVENTS[0].startAt);
    expect(first.querySelector('[data-id="month"]').textContent).toBe(
      start.toLocaleDateString(undefined, { month: "short" }).toUpperCase()
    );
    expect(first.querySelector('[data-id="day"]').textContent).toBe(
      String(start.getDate())
    );
    expect(first.querySelector(".ev__title").textContent).toBe(
      "Alumni coffee meet-up"
    );
    // The whole row is the details toggle.
    expect(
      first
        .querySelector('[data-id="details-toggle"]')
        .classList.contains("ir-row")
    ).toBe(true);
    const meta = first.querySelector('[data-id="meta"]').textContent;
    expect(meta).toContain(
      start.toLocaleDateString(undefined, { weekday: "short" })
    );
    expect(meta).toContain(timeText(EVENTS[0].startAt, false));
    expect(meta).toContain(timeText(EVENTS[0].endAt, true));
    expect(meta).toContain("Denver, CO");
    const second = cards[1].querySelector('[data-id="meta"]').textContent;
    expect(second).toContain(timeText(EVENTS[1].startAt, true));
    expect(second).toContain("Online");
    // The date block is decorative; the full date is in the accessible text.
    expect(first.querySelector(".ev__date").getAttribute("aria-hidden")).toBe(
      "true"
    );
    expect(first.querySelector('[data-id="when"]').textContent).toContain(
      start.toLocaleDateString(undefined, {
        weekday: "long",
        month: "long",
        day: "numeric"
      })
    );
  });

  it("Details toggles the description and a safe Learn more link", async () => {
    getEvents.mockResolvedValue({ ok: true, error: null, events: EVENTS });
    const el = build();
    await flush();
    const card = qa(el, '[data-id="event"]')[0];
    const toggle = card.querySelector('[data-id="details-toggle"]');
    expect(toggle.getAttribute("aria-expanded")).toBe("false");
    expect(card.querySelector('[data-id="details"]')).toBeNull();
    toggle.click();
    await flush();
    expect(toggle.getAttribute("aria-expanded")).toBe("true");
    const details = card.querySelector('[data-id="details"]');
    expect(details).not.toBeNull();
    // The details are only in the DOM when open, so the toggle has no aria-controls (it would
    // point at a missing element while closed); aria-expanded carries the state.
    expect(toggle.hasAttribute("aria-controls")).toBe(false);
    expect(details.textContent).toContain("Coffee and conversation.");
    const link = details.querySelector('[data-id="learn-more"]');
    expect(link.getAttribute("href")).toBe("https://example.org/coffee");
    expect(link.getAttribute("target")).toBe("_blank");
    expect(link.getAttribute("rel")).toBe("noopener noreferrer");
    expect(link.textContent).toContain("Learn more");
    toggle.click();
    await flush();
    expect(card.querySelector('[data-id="details"]')).toBeNull();
  });

  it("shows no Details button for an event with nothing more to show", async () => {
    getEvents.mockResolvedValue({ ok: true, error: null, events: EVENTS });
    const el = build();
    await flush();
    const card = qa(el, '[data-id="event"]')[1];
    expect(card.querySelector('[data-id="details-toggle"]')).toBeNull();
  });

  it("renders descriptions as text, never markup", async () => {
    getEvents.mockResolvedValue({ ok: true, error: null, events: EVENTS });
    const el = build();
    await flush();
    const card = qa(el, '[data-id="event"]')[2];
    card.querySelector('[data-id="details-toggle"]').click();
    await flush();
    const details = card.querySelector('[data-id="details"]');
    expect(details.querySelector("b")).toBeNull();
    expect(details.textContent).toContain("<b>Plain</b> text only");
  });

  it("never links a non-https url", async () => {
    getEvents.mockResolvedValue({
      ok: true,
      error: null,
      events: [
        { ...EVENTS[0], link: ["javascript", ":alert(1)"].join("") },
        { ...EVENTS[2], key: "e2", link: "http://example.org" }
      ]
    });
    const el = build();
    await flush();
    qa(el, '[data-id="details-toggle"]').forEach((b) => b.click());
    await flush();
    expect(qa(el, '[data-id="learn-more"]')).toHaveLength(0);
  });

  it("filter chips: All plus the categories present, with aria-pressed", async () => {
    getEvents.mockResolvedValue({ ok: true, error: null, events: EVENTS });
    const el = build();
    await flush();
    const group = q(el, '[data-id="chips"]');
    expect(group.getAttribute("role")).toBe("group");
    expect(group.getAttribute("aria-label")).toBe("Filter events");
    const chips = qa(el, '[data-id="chip"]');
    expect(chips.map((c) => c.textContent.trim())).toEqual([
      "All",
      "Meetings",
      "Social",
      "Workshops"
    ]);
    expect(chips.map((c) => c.getAttribute("aria-pressed"))).toEqual([
      "true",
      "false",
      "false",
      "false"
    ]);
    chips[2].click();
    await flush();
    const after = qa(el, '[data-id="chip"]');
    expect(after[0].getAttribute("aria-pressed")).toBe("false");
    expect(after[2].getAttribute("aria-pressed")).toBe("true");
    const cards = qa(el, '[data-id="event"]');
    expect(cards).toHaveLength(1);
    expect(cards[0].querySelector(".ev__title").textContent).toBe(
      "Alumni coffee meet-up"
    );
    expect(q(el, '[data-id="count"]').textContent).toBe("Showing 1 event");
    after[0].click();
    await flush();
    expect(qa(el, '[data-id="event"]')).toHaveLength(3);
  });

  it("shows the empty state when there are no upcoming events", async () => {
    getEvents.mockResolvedValue({ ok: true, error: null, events: [] });
    const el = build();
    await flush();
    expect(q(el, '[data-id="empty"]').textContent.trim()).toBe(
      "No upcoming events yet. Check back soon."
    );
    expect(q(el, '[data-id="chips"]')).toBeNull();
  });

  it("SESSION_INVALID clears the session and shows the expired message", async () => {
    getEvents.mockResolvedValue({ ok: false, error: "SESSION_INVALID" });
    const el = build();
    await flush();
    expect(getToken()).toBeNull();
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link ran out"
    );
  });

  it("a temporary failure keeps the session and retries", async () => {
    getEvents.mockResolvedValueOnce({ ok: false, error: "UNAVAILABLE" });
    const el = build();
    await flush();
    expect(getToken()).toBe("sess-1");
    getEvents.mockResolvedValueOnce({ ok: true, error: null, events: EVENTS });
    q(el, '[data-id="retry"]').click();
    await flush();
    expect(qa(el, '[data-id="event"]')).toHaveLength(3);
  });

  it("without a session shows the expired message; unverified goes to /verify", async () => {
    clearSession();
    const el = build();
    await flush();
    expect(getEvents).not.toHaveBeenCalled();
    expect(q(el, '[data-id="message"]').textContent).toContain(
      "This link ran out"
    );
    document.body.removeChild(el);
    setToken("sess-2");
    build();
    await flush();
    expect(navigate).toHaveBeenCalledWith("/verify");
    expect(getEvents).not.toHaveBeenCalled();
  });
});
