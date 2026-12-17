/**
 * Session helpers for the Intrepid Connect alumni screens.
 *
 * The session token lives in JS memory and in sessionStorage (so it survives a page load inside
 * one browser tab) and is cleared on sign-out. It is never put in a URL and never logged.
 * sessionStorage access is wrapped in try/catch because private browsing modes can throw.
 * Later hardening: move the token to an HttpOnly, SameSite cookie set by the server.
 */
import basePath from "@salesforce/community/basePath";

const TOKEN_KEY = "intrepidConnect.session";
const FIRST_RUN_KEY = "intrepidConnect.needsFirstRun";
const VERIFIED_KEY = "intrepidConnect.verified";

let memoryToken = null;
let memoryVerified = false;

function storageGet(key) {
  try {
    return window.sessionStorage.getItem(key);
  } catch {
    return null;
  }
}
function storageSet(key, value) {
  try {
    window.sessionStorage.setItem(key, value);
  } catch {
    // Storage unavailable: the in-memory copy still works for this page.
  }
}
function storageRemove(key) {
  try {
    window.sessionStorage.removeItem(key);
  } catch {
    // Nothing to clear.
  }
}

export function getToken() {
  if (!memoryToken) {
    memoryToken = storageGet(TOKEN_KEY);
  }
  return memoryToken || null;
}

export function setToken(token) {
  memoryToken = token || null;
  if (memoryToken) {
    storageSet(TOKEN_KEY, memoryToken);
  } else {
    storageRemove(TOKEN_KEY);
  }
}

export function clearSession() {
  memoryToken = null;
  memoryVerified = false;
  storageRemove(TOKEN_KEY);
  storageRemove(FIRST_RUN_KEY);
  storageRemove(VERIFIED_KEY);
}

/**
 * Identity-verified flag for the current session (memory + sessionStorage, cleared with it).
 * Set when redeemLink says no identity check is needed or confirmIdentity succeeds. Screens use
 * it to send an unverified session back to /verify instead of calling Apex and losing the
 * session (the link itself is single use, so it cannot be redeemed again).
 */
export function setVerified(value) {
  memoryVerified = value === true;
  if (memoryVerified) {
    storageSet(VERIFIED_KEY, "1");
  } else {
    storageRemove(VERIFIED_KEY);
  }
}

export function isVerified() {
  return memoryVerified || storageGet(VERIFIED_KEY) === "1";
}

export function setNeedsFirstRun(value) {
  if (value) {
    storageSet(FIRST_RUN_KEY, "1");
  } else {
    storageRemove(FIRST_RUN_KEY);
  }
}

export function needsFirstRun() {
  return storageGet(FIRST_RUN_KEY) === "1";
}

/** Absolute site path, for example sitePath("/home") is "/connect/home". */
export function sitePath(path) {
  const base = (basePath || "").replace(/\/+$/, "");
  return base + path;
}

/** Full page navigation inside the site (the token travels in sessionStorage, not the URL). */
export function navigate(path) {
  window.location.assign(sitePath(path));
}

/**
 * Reads the link token from a "#t=..." fragment and removes the fragment from the address bar
 * (history.replaceState) before anything else uses it. Returns null when there is no fragment.
 */
export function takeFragmentToken() {
  const hash = window.location.hash || "";
  if (!hash) {
    return null;
  }
  try {
    window.history.replaceState(
      window.history.state,
      "",
      window.location.pathname + window.location.search
    );
  } catch {
    // Fall through: the token is still handled, only the address bar keeps the fragment.
  }
  const params = new URLSearchParams(hash.replace(/^#/, ""));
  const token = params.get("t");
  return token ? token.trim() : "";
}

/**
 * Apex error code returned only when the session token fails validation (unknown, expired,
 * revoked or not yet verified; the server makes these indistinguishable). Any other failure
 * (UNAVAILABLE) is temporary: keep the session and offer a retry.
 */
export const SESSION_INVALID = "SESSION_INVALID";

/** True when an Apex result says the session is gone (not a temporary failure). */
export function isSessionInvalid(result) {
  return !!result && result.error === SESSION_INVALID;
}

/** Team hours shown in the app; matches AlumniAppController.BUSINESS_HOURS. */
export const BUSINESS_HOURS = "Mon–Fri, 8:00 AM–5:00 PM MT";

export const LINK_EXPIRED_MESSAGE =
  "This link ran out or doesn't work. Please ask your coordinator for a new link.";
export const TRY_AGAIN_MESSAGE =
  "Something went wrong on our side. Please try again in a moment.";

/** Shown when a sobriety date in the future is chosen (Home and My recovery). */
export const DATE_FUTURE_MESSAGE =
  "Please choose a date that isn't in the future.";
/** Shown when updateSobrietyDate fails for any reason but an expired session. */
export const DATE_SAVE_FAILED_MESSAGE =
  "We couldn't save that date. Please check it and try again.";

/** Today's date in the browser's time zone as YYYY-MM-DD (the max of a date input). */
export function todayIso() {
  const d = new Date();
  const pad = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

/**
 * Digits (and a leading +) of a phone number for a tel: or sms: link, or "" when there are none.
 * Example: "(303) 555-0142" gives "3035550142". An extension ("x12", "ext. 12", "extension 12",
 * "#12") is dropped, since a dialler cannot use it: "303-555-0100 x12" gives "3035550100".
 */
export function phoneDigits(phone) {
  const raw = String(phone || "")
    .trim()
    .split(/\s*(?:x|ext\.?|extension|#)\s*\d/i)[0];
  const digits = raw.replace(/\D/g, "");
  if (!digits) {
    return "";
  }
  return (raw.startsWith("+") ? "+" : "") + digits;
}
