# edge-dev/main.tf - dev.neon1.tech: a private copy of neon1.tech for looking at changes before they
# ship. Its own bucket, distribution, release store, and one function (site/functions/dev-router.js)
# that shows the not-found page to anyone without the signed cookie sign-in sets (sign-in.tf). Nothing here is shared with
# the live site except the certificate, the hosted zone, and (read-only) the assistant's API.


# The dev host and the AWS managed policies the behaviors use
locals {
  host = "dev.${var.domain}"
  # Serves the standby screen itself behind the dev sign-in, for testing the standby host's behavior
  standby_host = "standby-dev.${var.domain}"

  # Same header values as the live site, so dev shows what production would
  hsts_max_age     = 63072000
  permissions_rule = "camera=(), microphone=(), geolocation=(), payment=(), usb=()"

  caching_optimized_policy = "658327ea-f89d-4fab-a63d-7e88639e58f6"
  caching_disabled_policy  = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"

  # The live site's CSP; the portal's adds its documents bucket (the dev one here)
  csp_common = [
    "default-src 'self'",
    "script-src 'self'",
    "style-src 'self'",
    "img-src 'self' data:",
    "font-src 'self'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
  ]
  bright_files = "https://bright-dev-materials-${data.aws_caller_identity.current.account_id}.s3.us-east-1.amazonaws.com https://bright-dev-materials-${data.aws_caller_identity.current.account_id}.s3.amazonaws.com"
  csp = {
    # The sign-in screen: its own styles and script, by hash, with the shared frame (bar, footer, background), stylesheets, and fonts. Without a key the same address
    # answers with the site's not-found page, which loads its own styles and script from /shared
    signin = "default-src 'none'; style-src 'self' 'sha256-${base64sha256(file("${path.module}/../site/functions/signin.css"))}'; script-src 'self' 'sha256-${base64sha256(file("${path.module}/../site/functions/signin.js"))}'; font-src 'self'; img-src 'self' data:; base-uri 'none'; form-action 'self'; frame-ancestors 'none'"
    # Public pages also load Cloudflare Turnstile, the bot check on Neo's chat (script and its frame)
    site = join("; ", concat(
      [for d in local.csp_common : d == "script-src 'self'" ? "script-src 'self' https://challenges.cloudflare.com" : d],
      ["frame-src https://challenges.cloudflare.com", "connect-src 'self'", "upgrade-insecure-requests"],
    ))
    # Bright uploads and shows a learner's materials straight from its private bucket, by short-lived signed links,
    # and reaches LiveKit Cloud for the room's audio and video
    bright = join("; ", concat(
      [for d in local.csp_common : d == "img-src 'self' data:" ? "img-src 'self' data: blob: ${local.bright_files}" : d],
      ["media-src 'self' blob: ${local.bright_files}", "connect-src 'self' ${local.bright_files} wss://*.livekit.cloud https://*.livekit.cloud", "upgrade-insecure-requests"],
    ))
    # Bright's simulations (pinned Chalk & Code sims): embedded by Bright's own pages only. A few sims carry inline styles
    bright_sims = "sandbox allow-scripts; default-src 'self'; script-src 'self' https://dev.neon1.tech; style-src 'self' https://dev.neon1.tech 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self'; connect-src 'none'; object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'self'; upgrade-insecure-requests"
    # PhET's sims, pinned by checksum in neon1-bright: each build is one file with inline scripts, and newer builds compile
    # code at load, so this path alone allows both. Nothing may load from or report to another site, which also stops PhET's own analytics
    bright_phet = "sandbox allow-scripts; default-src 'self'; script-src 'self' https://dev.neon1.tech 'unsafe-inline' 'unsafe-eval'; style-src 'self' https://dev.neon1.tech 'unsafe-inline'; img-src 'self' data: blob:; media-src 'self' data: blob:; font-src 'self' data:; connect-src data: blob:; worker-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'self'; upgrade-insecure-requests"
    # The portal also loads Cloudflare Turnstile, the bot check on its sign-up form (script and its frame)
    portal = join("; ", concat(
      [for d in local.csp_common : d == "script-src 'self'" ? "script-src 'self' https://challenges.cloudflare.com" : d],
      ["frame-src https://challenges.cloudflare.com", "connect-src 'self' https://neon1-1neon-docs-dev.s3.us-east-1.amazonaws.com"],
    ))
  }
}
