import { LightningElement, api } from "lwc";

const RADIUS = 52;
const CIRCUMFERENCE = 2 * Math.PI * RADIUS;

function wholeNumber(value) {
  const n = Number(value);
  return Number.isFinite(n) ? Math.max(0, Math.round(n)) : 0;
}

function plural(n, word) {
  return `${n} ${word}${n === 1 ? "" : "s"}`;
}

/**
 * Compact recovery card: a small donut of days in recovery, filled toward the next milestone,
 * with "80 days to 6 months" underneath. Same size and styles as the check-ins card
 * (alumniTheme .ir-stat) so the two sit side by side. Renders nothing when daysSober is missing;
 * Home shows its own "Add your sobriety date" card instead. The svg carries the full-sentence
 * label, so the ring centre and the caption are hidden from assistive tech.
 */
export default class AlumniRecoveryRing extends LightningElement {
  @api daysSober;
  @api daysToNextMilestone;
  @api nextMilestoneLabel;

  get hasData() {
    return this.daysSober !== null && this.daysSober !== undefined;
  }

  get days() {
    return wholeNumber(this.daysSober);
  }

  get unitText() {
    return this.days === 1 ? "day" : "days";
  }

  get hasMilestone() {
    return (
      this.daysToNextMilestone !== null &&
      this.daysToNextMilestone !== undefined &&
      !!this.nextMilestoneLabel
    );
  }

  get toNext() {
    return wholeNumber(this.daysToNextMilestone);
  }

  get daysToText() {
    return plural(this.toNext, "day");
  }

  /** "90-day" reads as "90 days" in the short caption; "6 months" and "1 year" stay as they are. */
  get milestoneText() {
    const label = String(this.nextMilestoneLabel || "");
    const match = /^(\d+)-day$/.exec(label);
    return match ? `${match[1]} days` : label;
  }

  get ariaLabel() {
    let label = `${plural(this.days, "day")} in recovery.`;
    if (this.hasMilestone) {
      label += ` ${this.daysToText} until your ${this.nextMilestoneLabel} milestone.`;
    }
    return label;
  }

  get progress() {
    const total = this.days + (this.hasMilestone ? this.toNext : 0);
    return total > 0 ? Math.min(this.days / total, 1) : 0;
  }

  get circumference() {
    return CIRCUMFERENCE.toFixed(2);
  }

  get offset() {
    return (CIRCUMFERENCE * (1 - this.progress)).toFixed(2);
  }

  get fillClass() {
    return (
      "ir-stat__fill" + (this.progress === 0 ? " ir-stat__fill--empty" : "")
    );
  }
}
