// site/functions/signin.js - The dev sign-in's steps: the email link's code, and the passkey. dev-auth.mjs puts it in the page; the header policy allows
// exactly these bytes (edge-dev/main.tf). The look is the shared frame's (/shared/site-frame.js).
// The email's link carries the code after "#", which browsers never send to a server. Take it out of
// the address and post it
function useLink() {
  const form = document.forms.namedItem("link");
  const found = /^#code=(\d{6,8})$/.exec(location.hash);
  if (!form || !found) return;
  history.replaceState(null, "", location.pathname);
  form.elements.namedItem("code").value = found[1];
  form.requestSubmit();
}
// WebAuthn's binary fields travel as base64url
const fromB64 = (s) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(s.length / 4) * 4, "=")), (c) => c.charCodeAt(0));
const toB64 = (b) => (b ? btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "") : null);
// 1NEON's passkeyAssertion (neon1-1NEON apps/web/src/lib/passkey.ts): Cognito's options in, its CREDENTIAL value out
async function passkeyAssertion(options) {
  const cred = await navigator.credentials.get({
    publicKey: {
      challenge: fromB64(options.challenge),
      timeout: options.timeout,
      rpId: options.rpId,
      userVerification: options.userVerification,
      allowCredentials: options.allowCredentials?.map((c) => ({ ...c, id: fromB64(c.id) })),
    },
  });
  if (!cred) throw new Error("No passkey was chosen.");
  const r = cred.response;
  return JSON.stringify({
    id: cred.id,
    rawId: toB64(cred.rawId),
    type: cred.type,
    authenticatorAttachment: cred.authenticatorAttachment ?? undefined,
    clientExtensionResults: cred.getClientExtensionResults(),
    response: {
      clientDataJSON: toB64(r.clientDataJSON),
      authenticatorData: toB64(r.authenticatorData),
      signature: toB64(r.signature),
      userHandle: toB64(r.userHandle),
    },
  });
}
function usePasskey() {
  const form = document.forms.namedItem("passkey");
  const button = form?.querySelector("[data-use-passkey]");
  if (!button) return;
  const problem = document.querySelector("[data-passkey-problem]");
  button.addEventListener("click", async () => {
    button.disabled = true;
    problem.hidden = true;
    try {
      form.elements.namedItem("passkey").value = await passkeyAssertion(JSON.parse(form.dataset.options));
      form.requestSubmit();
    } catch {
      problem.hidden = false;
      button.disabled = false;
    }
  });
}
addEventListener("DOMContentLoaded", () => {
  useLink();
  usePasskey();
});
