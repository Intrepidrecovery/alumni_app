import { LightningElement, api } from "lwc";

const RADIUS = 52;
const CIRCUMFERENCE = 2 * Math.PI * RADIUS;
const DEFAULT_WINDOW = 30;

function wholeNumber(value) {
  const n = Number(value);
  return Number.isFinite(n) ? Math.max(0, Math.round(n)) : 0;
}

/**
 * Compact check-in KPI card: a small donut of days checked in out of the last windowDays, with
 * the current streak (2+ days) or a short encouraging caption. Sized to sit beside the recovery
 * card in a two-column grid (styles in alumniTheme .ir-stat). Renders nothing when completed is
 * missing (stats could not be read). Wording stays neutral and kind at every count; it never
 * mentions missed days. The svg carries the full-sentence label (count, window and streak), so
 * the ring centre and the streak caption are hidden from assistive tech to avoid reading twice.
 */
export default class AlumniCheckInRing extends LightningElement {
  @api completed;
  @api windowDays;
  @api streak;

  get hasData() {
    return this.completed !== null && this.completed !== undefined;
  }

  get window() {
    const w = wholeNumber(this.windowDays);
    return w > 0 ? w : DEFAULT_WINDOW;
  }

  get count() {
    return Math.min(wholeNumber(this.completed), this.window);
  }

  get streakDays() {
    return wholeNumber(this.streak);
  }

  get showStreak() {
    return this.streakDays >= 2;
  }

  get streakText() {
    return `${this.streakDays}-day streak`;
  }

  get unitText() {
    return `of ${this.window}`;
  }

  get noteText() {
    return this.count === 0
      ? "Check in to start your count"
      : "Every check-in counts";
  }

  get ariaLabel() {
    let label = `${this.count} of the last ${this.window} days checked in.`;
    if (this.showStreak) {
      label += ` ${this.streakText}.`;
    }
    return label;
  }

  get circumference() {
    return CIRCUMFERENCE.toFixed(2);
  }

  get offset() {
    return (CIRCUMFERENCE * (1 - this.count / this.window)).toFixed(2);
  }

  get fillClass() {
    // A zero-length round-capped stroke still draws a dot: hide it at 0.
    return "ir-stat__fill" + (this.count === 0 ? " ir-stat__fill--empty" : "");
  }
}
