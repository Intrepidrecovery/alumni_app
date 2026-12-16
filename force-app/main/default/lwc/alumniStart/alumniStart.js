import { LightningElement } from "lwc";
import redeemLink from "@salesforce/apex/AlumniAppController.redeemLink";
import {
  takeFragmentToken,
  getToken,
  setToken,
  clearSession,
  setNeedsFirstRun,
  setVerified,
  isVerified,
  navigate,
  LINK_EXPIRED_MESSAGE,
  TRY_AGAIN_MESSAGE
} from "c/alumniSession";

/**
 * Landing screen for the personal link {site}/start#t={token}.
 * The fragment is removed from the address bar before redeemLink is called, so the token never
 * stays in history, bookmarks or screenshots. Every failure shows one neutral message.
 */
export default class AlumniStart extends LightningElement {
  loading = true;
  message = "";

  connectedCallback() {
    this.start();
  }

  async start() {
    const token = takeFragmentToken();
    if (!token) {
      if (token === null && getToken()) {
        // Already has a session in this tab (for example Back from /verify): keep it, because
        // the link is single use. Unverified sessions go back to the identity check.
        navigate(isVerified() ? "/home" : "/verify");
        return;
      }
      this.fail(LINK_EXPIRED_MESSAGE);
      return;
    }
    clearSession();
    let result;
    try {
      result = await redeemLink({ token });
    } catch {
      this.fail(TRY_AGAIN_MESSAGE);
      return;
    }
    if (!result || result.ok !== true || !result.sessionToken) {
      this.fail(LINK_EXPIRED_MESSAGE);
      return;
    }
    setToken(result.sessionToken);
    setNeedsFirstRun(result.needsFirstRun === true);
    setVerified(result.needsIdentity === false);
    if (result.needsIdentity !== false) {
      navigate("/verify");
    } else if (result.needsFirstRun) {
      navigate("/welcome");
    } else {
      navigate("/home");
    }
  }

  fail(message) {
    this.loading = false;
    this.message = message;
  }
}
