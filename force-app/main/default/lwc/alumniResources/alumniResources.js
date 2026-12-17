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

/** Defence in depth: the server already sends https links only. */
function safeLink(link) {
  return typeof link === "string" && /^https:\/\/\S+$/i.test(link.trim())
    ? link.trim()
    : null;
}

/**
 * Resources: a built-in "Need help right now?" 988 / 911 card that is ALWAYS shown first (also
 * while loading, on errors and when the session has expired; it never comes from the database),
 * then the published resources from getResources grouped under their category headings in the
 * order the server sends (Urgent help first, in the navy support style). External links open in
 * a new tab with rel="noopener noreferrer"; phone numbers become tel: links.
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
      const urgent = category === URGENT;
      group.items.push({
        key: r.key || `resource-${index}`,
        title: r.title,
        description: r.description,
        url,
        tel: digits ? `tel:${digits}` : null,
        className: "ir-card res" + (urgent ? " res--urgent" : ""),
        openClass:
          "ir-btn res__btn" +
          (urgent ? " res__btn--urgent" : " ir-btn--outline"),
        callClass:
          "ir-btn res__btn" +
          (urgent ? " res__btn--urgent" : " ir-btn--outline")
      });
    });
    return groups;
  }

  handleRetry() {
    this.load();
  }
}
