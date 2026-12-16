import { LightningElement, api } from "lwc";

const TABS = [
  { key: "home", label: "Home", href: "./", enabled: true },
  { key: "recovery", label: "Recovery", href: "#", enabled: false },
  { key: "checkin", label: "Check-in", href: "./check-in", enabled: true },
  { key: "events", label: "Events", href: "#", enabled: false },
  { key: "resources", label: "Resources", href: "#", enabled: false },
  { key: "support", label: "Support", href: "#", enabled: false }
];

export default class AlumniShell extends LightningElement {
  /** Key of the active tab: home | checkin (others are disabled this release). */
  @api active = "home";

  get tabs() {
    return TABS.map((t) => {
      const isActive = t.key === this.active && t.enabled;
      return {
        ...t,
        disabled: !t.enabled,
        ariaCurrent: isActive ? "page" : null,
        ariaDisabled: t.enabled ? null : "true",
        title: t.enabled ? null : "Coming soon",
        tabindex: t.enabled ? null : "-1",
        href: t.enabled ? t.href : null,
        className:
          "tab" +
          (isActive ? " tab--active" : "") +
          (t.enabled ? "" : " tab--disabled")
      };
    });
  }
}
