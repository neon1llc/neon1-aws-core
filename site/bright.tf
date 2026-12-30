# site/bright.tf - bright at neon1.tech/bright (resources owned by the neon1llc/neon1-bright repo,
# infra/envs/prod), when var.bright is on. The same routes and headers as edge-dev's bright, without
# the dev gate and noindex: the API through its secret header, bright's app and sims from bright/ in
# this stack's bucket, and the pinned PhET sims under their own policy. The behaviors are in distribution.tf.


locals {
  # bright uploads and shows a learner's materials straight from its private bucket, by short-lived signed links
  bright_files = "https://bright-prod-materials-${var.expected_account_id}.s3.us-east-1.amazonaws.com https://bright-prod-materials-${var.expected_account_id}.s3.amazonaws.com"

  bright_csp = {
    # The site's policy, plus its materials and, once rooms are on, the one LiveKit project that carries their audio and video
    app = join("; ", [
      "default-src 'self'",
      "script-src 'self'",
      "style-src 'self'",
      "img-src 'self' data: blob: ${local.bright_files}",
      "font-src 'self'",
      "object-src 'none'",
      "base-uri 'self'",
      "form-action 'self'",
      "frame-ancestors 'none'",
      "media-src 'self' blob: ${local.bright_files}",
      "connect-src 'self' ${local.bright_files}${var.bright_rooms_host == "" ? "" : " wss://${var.bright_rooms_host} https://${var.bright_rooms_host}"}",
      "upgrade-insecure-requests",
    ])
    # bright's simulations (pinned Chalk & Code sims): embedded by bright's own pages only. A few sims carry inline styles
    sims = "sandbox allow-scripts; default-src 'self'; script-src 'self' https://neon1.tech; style-src 'self' https://neon1.tech 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self'; connect-src 'none'; object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'self'; upgrade-insecure-requests"
    # PhET's sims, pinned by checksum in neon1-bright: each build is one file with inline scripts, and newer builds compile
    # code at load, so this path alone allows both. Nothing may load from or report to another site, which also stops PhET's own analytics
    phet = "sandbox allow-scripts; default-src 'self'; script-src 'self' https://neon1.tech 'unsafe-inline' 'unsafe-eval'; style-src 'self' https://neon1.tech 'unsafe-inline'; img-src 'self' data: blob:; media-src 'self' data: blob:; font-src 'self' data:; connect-src data: blob:; worker-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'self'; upgrade-insecure-requests"
  }
}


# Published by neon1-bright infra/envs/prod. Apply that stack first
data "aws_ssm_parameter" "bright" {
  for_each = var.bright ? toset(["api_domain", "origin_secret"]) : toset([])
  name     = "/bright/prod/${each.key}"
}


# /bright redirects to /bright/; bright's files pass, app routes get its shell, anything else is not found
resource "aws_cloudfront_function" "bright_router" {
  count   = var.bright ? 1 : 0
  name    = "neon1-bright-router"
  runtime = "cloudfront-js-2.0"
  comment = "bright: www to the apex, /bright -> /bright/, app routes render the shell"
  publish = true
  code    = replace(file("${path.module}/functions/bright-router.js"), local.comment_lines, "")

  # Reads the standby switch from the site's release store
  key_value_store_associations = [aws_cloudfront_key_value_store.site_release.arn]
}


# The site's headers with bright's policy. Only the sims may be framed, and only by bright's own pages
resource "aws_cloudfront_response_headers_policy" "bright" {
  for_each = var.bright ? local.bright_csp : {}

  name    = "neon1-bright-${each.key}-headers"
  comment = "bright ${each.key} security headers"

  security_headers_config {
    content_security_policy {
      content_security_policy = each.value
      override                = true
    }
    strict_transport_security {
      access_control_max_age_sec = local.hsts_max_age
      include_subdomains         = true
      preload                    = true
      override                   = true
    }
    content_type_options { override = true }
    frame_options {
      frame_option = each.key == "app" ? "DENY" : "SAMEORIGIN"
      override     = true
    }
    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }
  }

  custom_headers_config {
    items {
      header = "Permissions-Policy"
      # bright's room uses the camera, microphone, and screen sharing on its own pages
      value    = each.key == "app" ? "camera=(self), microphone=(self), display-capture=(self), geolocation=(), payment=(), usb=()" : local.permissions_rule
      override = true
    }
  }

  # S3's own headers say what the origin is and name object versions
  remove_headers_config {
    dynamic "items" {
      for_each = toset(["Server", "x-amz-version-id", "x-amz-server-side-encryption"])
      content {
        header = items.value
      }
    }
  }
}
