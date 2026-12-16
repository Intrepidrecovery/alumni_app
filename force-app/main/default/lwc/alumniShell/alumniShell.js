import { LightningElement, api } from "lwc";
import { sitePath } from "c/alumniSession";

const TABS = [
  { key: "home", label: "Home", href: "/home", enabled: true },
  { key: "recovery", label: "Recovery", href: "#", enabled: false },
  { key: "checkin", label: "Check-in", href: "/check-in", enabled: true },
  { key: "events", label: "Events", href: "#", enabled: false },
  { key: "resources", label: "Resources", href: "#", enabled: false },
  { key: "support", label: "Support", href: "#", enabled: false }
];

export default class AlumniShell extends LightningElement {
  /** Key of the active tab: home | checkin (others are disabled this release). */
  @api active = "home";
  /** "app" shows the tabs; "auth" hides them for the sign-in and first-run screens. */
  @api variant = "app";

  get showNav() {
    return this.variant !== "auth";
  }

  get tabs() {
    return TABS.map((t) => {
      const isActive = t.key === this.active && t.enabled;
      return {
        ...t,
        disabled: !t.enabled,
        ariaCurrent: isActive ? "page" : null,
        // Absolute site paths: relative hrefs break under the /connect prefix.
        href: t.enabled ? sitePath(t.href) : null,
        className:
          "tab" +
          (isActive ? " tab--active" : "") +
          (t.enabled ? "" : " tab--disabled")
      };
    });
  }
}
