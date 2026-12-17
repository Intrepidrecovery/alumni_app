import { LightningElement, api } from "lwc";
import { sitePath } from "c/alumniSession";

const ICONS = {
  home: "M3 11l9-8 9 8v10a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z",
  recovery:
    "M12 21s-7-4.5-9.5-9A5.5 5.5 0 0 1 12 6a5.5 5.5 0 0 1 9.5 6c-2.5 4.5-9.5 9-9.5 9z",
  checkin: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM8.5 12.5l2.5 2.5 4.5-5",
  events:
    "M5 4h14a1 1 0 0 1 1 1v15a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zM4 9h16M8 2v4M16 2v4",
  resources: "M4 5a2 2 0 0 1 2-2h13v16H6a2 2 0 0 0-2 2zM4 19V5M8 7h7",
  support: "M4 5h16v11H9l-5 4z"
};

const TABS = [
  { key: "home", label: "Home", href: "/home", enabled: true },
  { key: "recovery", label: "Recovery", href: "/recovery", enabled: true },
  { key: "checkin", label: "Check-in", href: "/check-in", enabled: true },
  { key: "events", label: "Events", href: "/events", enabled: true },
  { key: "resources", label: "Resources", href: "/resources", enabled: true },
  { key: "support", label: "Support", href: "/support", enabled: true }
];

export default class AlumniShell extends LightningElement {
  /** Key of the active tab: home | recovery | checkin | events | resources | support. */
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
        icon: ICONS[t.key],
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
