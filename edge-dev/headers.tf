# edge-dev/headers.tf - The live site's and portal's response headers, plus noindex.


# The live site's and portal's headers, plus noindex on every response
resource "aws_cloudfront_response_headers_policy" "dev" {
  for_each = local.csp

  name    = "neon1-dev-${each.key}-headers"
  comment = "dev.neon1.tech ${each.key} headers (live site's, plus noindex)"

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
      frame_option = contains(["bright_sims", "bright_phet"], each.key) ? "SAMEORIGIN" : "DENY"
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
      # Bright's room uses the camera, microphone, and screen sharing on its own pages
      value    = each.key == "bright" ? "camera=(self), microphone=(self), display-capture=(self), geolocation=(), payment=(), usb=()" : local.permissions_rule
      override = true
    }
    items {
      header   = "X-Robots-Tag"
      value    = "noindex, nofollow"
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
  name    = "neon1-dev-font-headers"
  comment = "dev.neon1.tech fonts, readable by admin-dev"

  cors_config {
    access_control_allow_credentials = false
    origin_override                  = true
    access_control_allow_origins { items = ["https://admin-dev.neon1.tech"] }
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

  custom_headers_config {
    items {
      header   = "X-Robots-Tag"
      value    = "noindex, nofollow"
      override = true
    }
  }
}
