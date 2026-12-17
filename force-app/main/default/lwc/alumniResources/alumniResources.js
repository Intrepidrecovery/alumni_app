import { LightningElement } from "lwc";
import getResources from "@salesforce/apex/AlumniAppController.getResources";
import {
  getToken,
  clearSession,
  isVerified,
  navigate,
  isSessionInvalid,
  phoneDigits,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE
} from "c/alumniSession";

const URGENT = "Urgent help";
/** Built in, never from the database: the 988 row is on the page even when nothing loads. */
const BUILT_IN_988 = {
  key: "built-in-988",
  builtIn: true,
  title: "988 Suicide & Crisis Lifeline",
  description: "Call or text 988, any time, day or night.",
  category: URGENT,
  url: null,
  phone: "988"
};
const ICON_LINK =
  "M10 14a4 4 0 0 0 6 0l3-3a4 4 0 0 0-6-6l-1 1M14 10a4 4 0 0 0-6 0l-3 3a4 4 0 0 0 6 6l1-1";
const ICON_PHONE =
  "M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2z";

/** Defence in depth: the server already sends https links only. */
function safeLink(link) {
  return typeof link === "string" && /^https:\/\/\S+$/i.test(link.trim())
    ? link.trim()
    : null;
}

/**
 * Resources: the published resources from getResources as compact list rows grouped under their
 * category headings in the order the server sends, then an "Urgent help" group LAST with a
 * built-in 988 row that is ALWAYS shown (also while loading, on errors and when the link has run
 * out; it never comes from the database), followed by any published urgent resources. The whole row is the tap target: an https
 * link opens in a new tab with rel="noopener noreferrer"; a resource with only a phone number is
 * a tel: row; one with both gets a small Call button at the end of its row; one with neither
 * is shown as a plain row with nothing to open.
 */
export default class AlumniResources extends LightningElement {
  state = "loading"; // loading | ready | expired | error
  resources = [];
  message = "";

  connectedCallback() {
    this.load();
  }

  async load() {
    const sessionToken = getToken();
    if (!sessionToken) {
      this.expire();
      return;
    }
    if (!isVerified()) {
      navigate("/verify");
      return;
    }
    this.state = "loading";
    let result;
    try {
      result = await getResources({ sessionToken });
    } catch {
      this.fail();
      return;
    }
    if (!result || result.ok !== true) {
      if (isSessionInvalid(result)) {
        clearSession();
        this.expire();
        return;
      }
      this.fail();
      return;
    }
    this.resources = Array.isArray(result.resources) ? result.resources : [];
    this.state = "ready";
  }

  expire() {
    this.resources = [];
    this.state = "expired";
    this.message = LINK_EXPIRED_MESSAGE;
  }

  fail() {
    this.state = "error";
    this.message = TRY_AGAIN_MESSAGE;
  }

  get isLoading() {
    return this.state === "loading";
  }
  get isReady() {
    return this.state === "ready";
  }
  get showMessage() {
    return this.state === "expired" || this.state === "error";
  }
  get canRetry() {
    return this.state === "error";
  }
  get phoneIcon() {
    return ICON_PHONE;
  }
  /** Ready, but nothing published outside Urgent help. */
  get showEmpty() {
    return (
      this.isReady &&
      !this.resources.some((r) => (r.category || "Other") !== URGENT)
    );
  }

  /**
   * The published groups (ready only, Urgent help taken out), then the Urgent help group LAST
   * and ALWAYS: the built-in 988 row first, then any published urgent resources (a published
   * 988 row is not repeated).
   */
  get allGroups() {
    const published = this.isReady ? this.resources : [];
    const groups = this.groupsOf(
      published.filter((r) => (r.category || "Other") !== URGENT)
    );
    const urgent = this.groupsOf(
      [BUILT_IN_988].concat(
        published.filter(
          (r) =>
            (r.category || "Other") === URGENT && phoneDigits(r.phone) !== "988"
        )
      ),
      groups.length
    );
    return groups.concat(urgent);
  }

  /** Consecutive resources of one category form a group (the server sends them grouped). */
  groupsOf(list, offset = 0) {
    const groups = [];
    list.forEach((r, index) => {
      const category = r.category || "Other";
      let group = groups[groups.length - 1];
      if (!group || group.category !== category) {
        const n = offset + groups.length;
        group = {
          key: `group-${n}`,
          category,
          headingId: `group-title-${n}`,
          items: []
        };
        groups.push(group);
      }
      const url = safeLink(r.url);
      const digits = phoneDigits(r.phone);
      const tel = digits ? `tel:${digits}` : null;
      group.items.push({
        key: r.key || `resource-${offset}-${index}`,
        liId: r.builtIn ? "crisis-988" : "resource",
        title: r.title,
        description: r.description,
        kind: url ? "open" : "call",
        // No safe link and no phone: the row still shows, but there is nothing to open.
        href: url || tel || null,
        target: url ? "_blank" : null,
        rel: url ? "noopener noreferrer" : null,
        icon: url ? ICON_LINK : ICON_PHONE,
        srHint: url ? " (opens in a new tab)" : ", call",
        tel,
        extraCall: !!(url && tel)
      });
    });
    return groups;
  }

  handleRetry() {
    this.load();
  }
}
