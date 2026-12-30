# site/headers.tf - The response headers the site and the portal send.


# The marketing site's headers: same-origin scripts, styles, fonts, and connections only.
# The page keeps no inline scripts or styles (see neon1-site's README), so no hashes or nonces
resource "aws_cloudfront_response_headers_policy" "site" {
  name    = "neon1-site-headers"
  comment = "neon1.tech marketing site security headers"

  # CSP, HSTS matching the portal, no sniffing, no framing, and a strict referrer
  security_headers_config {
    content_security_policy {
      content_security_policy = join("; ", [
        "default-src 'self'",
        "script-src 'self'",
        "style-src 'self'",
        "img-src 'self' data:",
        "font-src 'self'",
        "connect-src 'self'",
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'none'",
        "upgrade-insecure-requests",
      ])
      override = true
    }
    strict_transport_security {
      access_control_max_age_sec = local.hsts_max_age
      include_subdomains         = true
      preload                    = true
      override                   = true
    }
    content_type_options { override = true }
    frame_options {
      frame_option = "DENY"
      override     = true
    }
    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }
  }

  # No device or payment access; the white rabbit needs only WebGL, which this doesn't touch
  custom_headers_config {
    items {
      header   = "Permissions-Policy"
      value    = local.permissions_rule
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


# Strict headers for the portal: same-origin scripts, and connections only to itself and its documents bucket
resource "aws_cloudfront_response_headers_policy" "portal" {
  name    = "neon1-1neon-headers"
  comment = "1NEON portal security headers"

  # CSP, HSTS for two years, no sniffing, no framing, and a strict referrer
  security_headers_config {
    content_security_policy {
      content_security_policy = join("; ", [
        "default-src 'self'",
        # Cloudflare Turnstile, the bot check on the sign-up form, loads its script and a small frame
        "script-src 'self' https://challenges.cloudflare.com",
        "frame-src https://challenges.cloudflare.com",
        "style-src 'self'",
        "img-src 'self' data:",
        "font-src 'self'",
        # Uploads go from the browser straight to the documents bucket with presigned links
        "connect-src 'self' https://neon1-1neon-docs-prod.s3.us-east-1.amazonaws.com",
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'none'",
      ])
      override = true
    }
    strict_transport_security {
      access_control_max_age_sec = local.hsts_max_age
      include_subdomains         = true
      preload                    = true
      override                   = true
    }
    content_type_options { override = true }
    frame_options {
      frame_option = "DENY"
      override     = true
    }
    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }
  }

  # No camera, microphone, location, or payment access
  custom_headers_config {
    items {
      header   = "Permissions-Policy"
      value    = local.permissions_rule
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


# The site's fonts, which admin may also load: its replay of a recorded visit draws the recorded page, and a font from
# another origin needs this say. Only admin's own address is named
resource "aws_cloudfront_response_headers_policy" "fonts" {
  name    = "neon1-site-font-headers"
  comment = "neon1.tech fonts, readable by admin"

  cors_config {
    access_control_allow_credentials = false
    origin_override                  = true
    access_control_allow_origins { items = ["https://admin.neon1.tech"] }
    access_control_allow_methods { items = ["GET", "HEAD"] }
    access_control_allow_headers { items = ["*"] }
  }

  security_headers_config {
    strict_transport_security {
      access_control_max_age_sec = local.hsts_max_age
      include_subdomains         = true
      preload                    = true
      override                   = true
    }
    content_type_options { override = true }
  }
}
