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
 * Resources: a built-in slim "Need help now?" 988 / 911 banner that is ALWAYS shown first (also
 * while loading, on errors and when the session has expired; it never comes from the database),
 * then the published resources from getResources as compact list rows grouped under their
 * category headings in the order the server sends. The whole row is the tap target: an https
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
  get hasResources() {
    return this.resources.length > 0;
  }

  /** Consecutive resources of one category form a group (the server sends them grouped). */
  get groups() {
    const groups = [];
    this.resources.forEach((r, index) => {
      const category = r.category || "Other";
      let group = groups[groups.length - 1];
      if (!group || group.category !== category) {
        group = {
          key: `group-${groups.length}`,
          category,
          headingId: `group-title-${groups.length}`,
          items: []
        };
        groups.push(group);
      }
      const url = safeLink(r.url);
      const digits = phoneDigits(r.phone);
      const tel = digits ? `tel:${digits}` : null;
      group.items.push({
        key: r.key || `resource-${index}`,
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
