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


# --- Origin bucket: private, owner-enforced; old versions expire within a week ---


resource "aws_s3_bucket" "dev" {
  bucket        = var.bucket_name
  force_destroy = true # dev content is rebuilt from git at any time
}


# No ACLs and no public access
resource "aws_s3_bucket_ownership_controls" "dev" {
  bucket = aws_s3_bucket.dev.id
  rule { object_ownership = "BucketOwnerEnforced" }
}


resource "aws_s3_bucket_public_access_block" "dev" {
  bucket                  = aws_s3_bucket.dev.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}


# Versioned like the live bucket, but dev keeps old copies only a few days
resource "aws_s3_bucket_versioning" "dev" {
  bucket = aws_s3_bucket.dev.id
  versioning_configuration { status = "Enabled" }
}


resource "aws_s3_bucket_lifecycle_configuration" "dev" {
  bucket = aws_s3_bucket.dev.id

  rule {
    id     = "expire-old-versions"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.dev]
}


# Only the dev distribution may read; listing lets a missing file answer 404 rather than 403
resource "aws_s3_bucket_policy" "dev" {
  bucket = aws_s3_bucket.dev.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowDevCloudFront"
        Effect    = "Allow"
        Principal = { Service = "cloudfront.amazonaws.com" }
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.dev.arn}/*"
        Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.dev.arn } }
      },
      {
        Sid       = "AllowDevCloudFrontMissingAs404"
        Effect    = "Allow"
        Principal = { Service = "cloudfront.amazonaws.com" }
        Action    = "s3:ListBucket"
        Resource  = aws_s3_bucket.dev.arn
        Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.dev.arn } }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.dev.arn, "${aws_s3_bucket.dev.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
    ]
  })
}


# --- Things the live site owns, read here ---


# The apex + wildcard certificate (site stack) already covers dev.neon1.tech
data "aws_acm_certificate" "site" {
  domain      = var.domain
  statuses    = ["ISSUED"]
  most_recent = true
}


# The assistant's API and the secret header it requires: dev's own copy (neon1-chat's Terraform, env = dev),
# so the dev corpus and the live one can differ
data "aws_ssm_parameter" "chat" {
  for_each = toset(["api_domain", "origin_secret"])
  name     = "/neon1-chat/dev/${each.key}"
}


# The live site's request policy for the assistant: content type and viewer address only
data "aws_cloudfront_origin_request_policy" "chat" {
  name = "neon1-chat-api"
}


# Amplify's dev collector (neon1-amplify infra/environments/dev) and the secret header it requires
data "aws_ssm_parameter" "amplify" {
  for_each = toset(["api_domain", "origin-secret"])
  name     = "/neon1-amplify/dev/${each.key}"
}

# Only the consent receipt, the privacy choices, and the two headers the collector checks or reads
resource "aws_cloudfront_origin_request_policy" "amplify_dev" {
  name    = "neon1-amplify-api-dev"
  comment = "Visitor monitoring on dev: the consent, device, and choice cookies"

  cookies_config {
    cookie_behavior = "whitelist"
    cookies {
      items = ["amplify_consent", "neon1_device", "neon1_device_request", "neon1_privacy"]
    }
  }

  headers_config {
    header_behavior = "whitelist"
    headers {
      items = [
        "content-type", "origin", "user-agent", "sec-gpc",
        "cloudfront-viewer-address", "cloudfront-viewer-country", "cloudfront-viewer-country-region-name",
        "cloudfront-viewer-city", "cloudfront-viewer-asn", "cloudfront-viewer-ja4-fingerprint",
      ]
    }
  }

  query_strings_config {
    query_string_behavior = "none"
  }
}

# 1NEON's dev backend (neon1-1NEON infra/envs/dev), when portal is on
data "aws_ssm_parameter" "portal" {
  for_each = var.portal ? toset(["app_bucket_domain", "api_domain", "origin_secret"]) : toset([])
  name     = "/1neon/dev/${each.key}"
}

# Bright's dev backend (neon1-bright infra/envs/dev), when bright is on
data "aws_ssm_parameter" "bright" {
  for_each = var.bright ? toset(["api_domain", "origin_secret"]) : toset([])
  name     = "/bright/dev/${each.key}"
}

# The portal API's request policy: every cookie and query string, the few headers the API reads, and
# CloudFront's own viewer address, which CloudFront always sets itself, so a caller can't choose the
# address the sign-up and contact limits and signature records see. The Host header stays out, since
# API Gateway answers only to its own name. Production and dev send the same ten (CloudFront's limit): the
# API refuses a form sent from another site by origin and sec-fetch-site, and names a sign-in's rough place
resource "aws_cloudfront_origin_request_policy" "portal_api_dev" {
  count   = var.portal ? 1 : 0
  name    = "neon1-1neon-api-dev"
  comment = "1NEON API on dev: cookies, query strings, the headers it reads, and the viewer address"

  cookies_config {
    cookie_behavior = "all"
  }

  headers_config {
    header_behavior = "whitelist"
    headers {
      items = [
        "content-type", "origin", "sec-fetch-site", "stripe-signature", "user-agent", "x-1neon",
        "CloudFront-Viewer-Address", "CloudFront-Viewer-City", "CloudFront-Viewer-Country",
        "CloudFront-Viewer-Country-Region-Name",
      ]
    }
  }

  query_strings_config {
    query_string_behavior = "all"
  }
}



# --- Edge: the release store and the gate ---


# The dev release, branch previews ("branch:<name>"), and the cookie key ("session"). The deploy sets
# the releases; the session key is set by hand (neon1-site's make dev-signout) and never passes
# through Terraform state. Terraform owns the store, never its keys
resource "aws_cloudfront_key_value_store" "dev" {
  name    = "neon1-site-dev"
  comment = "dev.neon1.tech release, branch previews, and gate key"
}


# One function for every behavior: the gate, then the live site's or the portal's routing.
# Built from the live routers by site/functions/build-dev.mjs (make dev-router)
resource "aws_cloudfront_function" "dev_router" {
  name    = "neon1-dev-router"
  runtime = "cloudfront-js-2.0"
  comment = "dev.neon1.tech: signed-cookie gate, then the site and portal routers"
  publish = true
  code    = file("${path.module}/../site/functions/dev-router.js")

  key_value_store_associations = [aws_cloudfront_key_value_store.dev.arn]
}


# The live maintenance page's two functions (site/maintenance.tf); the page reads dev's store
resource "aws_cloudfront_function" "maintenance" {
  for_each = { page = "maintenance", files = "maintenance-files" }

  name    = "neon1-${each.value}-dev"
  runtime = "cloudfront-js-2.0"
  comment = "dev.neon1.tech/maintenance/<product>/: the maintenance page's ${each.key}"
  publish = true
  # Without whole-line comments and empty lines, as in site/maintenance.tf
  code = replace(file("${path.module}/../site/functions/${each.value}.js"), "/(?m)^[ \\t]*(//.*)?\\n/", "")

  key_value_store_associations = each.key == "page" ? [aws_cloudfront_key_value_store.dev.arn] : []
}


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


# CloudFront signs every request to the dev buckets
resource "aws_cloudfront_origin_access_control" "dev" {
  name                              = "neon1-dev-oac"
  description                       = "dev.neon1.tech signs requests to its private S3 origins."
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}


# --- CDN ---


# Shaped like the live distribution; every behavior runs the gate
resource "aws_cloudfront_distribution" "dev" {
  enabled             = true
  comment             = "dev.neon1.tech: private preview of neon1.tech"
  default_root_object = "index.html"
  price_class         = "PriceClass_100"
  aliases             = [local.host, local.standby_host]
  is_ipv6_enabled     = true
  http_version        = "http2"

  # The dev site
  origin {
    origin_id                = "s3-dev"
    domain_name              = aws_s3_bucket.dev.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.dev.id
  }

  default_cache_behavior {
    target_origin_id           = "s3-dev"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_optimized_policy
    response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["site"].id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.dev_router.arn
    }

    # S3's errors never reach a visitor (not-found.tf)
    lambda_function_association {
      event_type   = "origin-response"
      lambda_arn   = aws_lambda_function.dev_not_found.qualified_arn
      include_body = false
    }
  }

  # Sign-in (sign-in.tf): the edge function answers every request itself, so the origin is never
  # reached and nothing is cached. Listed first so no other pattern can take these paths
  dynamic "ordered_cache_behavior" {
    for_each = toset(["/__signin", "/__auth"])
    content {
      path_pattern           = ordered_cache_behavior.value
      target_origin_id       = "s3-dev"
      viewer_protocol_policy = "https-only"
      # /__signin takes its own forms' posts (CloudFront allows GET and HEAD alone, or every method)
      allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      cached_methods             = ["GET", "HEAD"]
      cache_policy_id            = local.caching_disabled_policy
      origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_but_host.id
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["signin"].id

      lambda_function_association {
        event_type   = "origin-request"
        lambda_arn   = aws_lambda_function.dev_auth.qualified_arn
        include_body = true
      }
    }
  }

  # Each product's maintenance page, at /maintenance/<product>/, to look at while its own paths hold the real thing.
  # The functions answer every request themselves; the page only to signed-in devices
  dynamic "ordered_cache_behavior" {
    # A list, since CloudFront takes the first match and a map would sort the wider pattern first
    for_each = [["/maintenance/*maintenance.*", "files"], ["/maintenance", "page"], ["/maintenance/*", "page"]]
    content {
      path_pattern               = ordered_cache_behavior.value[0]
      target_origin_id           = "s3-dev"
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = local.caching_optimized_policy
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["site"].id

      function_association {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.maintenance[ordered_cache_behavior.value[1]].arn
      }
    }
  }

  # The live assistant, behind the same secret header the live site sends
  origin {
    origin_id   = "neon1-chat-api"
    domain_name = data.aws_ssm_parameter.chat["api_domain"].value

    custom_header {
      name  = "x-origin-verify"
      value = data.aws_ssm_parameter.chat["origin_secret"].value
    }

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  ordered_cache_behavior {
    path_pattern               = "/chat/api/*"
    target_origin_id           = "neon1-chat-api"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_disabled_policy
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.chat.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["site"].id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.dev_router.arn
    }
  }

  # --- Visit counting: same origin, never cached ---

  origin {
    origin_id   = "neon1-amplify-api-dev"
    domain_name = data.aws_ssm_parameter.amplify["api_domain"].value

    custom_header {
      name  = "x-neon1-origin"
      value = data.aws_ssm_parameter.amplify["origin-secret"].value
    }

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  ordered_cache_behavior {
    path_pattern               = "/amplify/v1/*"
    target_origin_id           = "neon1-amplify-api-dev"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_disabled_policy
    origin_request_policy_id   = aws_cloudfront_origin_request_policy.amplify_dev.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["site"].id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.dev_router.arn
    }
  }

  # --- Bright's dev API, when wired in; its app is under bright/ in the site bucket ---

  dynamic "origin" {
    for_each = var.bright ? [1] : []
    content {
      origin_id   = "bright-api-dev"
      domain_name = data.aws_ssm_parameter.bright["api_domain"].value

      # The API refuses anything without it
      custom_header {
        name  = "x-origin-verify"
        value = data.aws_ssm_parameter.bright["origin_secret"].value
      }

      custom_origin_config {
        http_port              = 80
        https_port             = 443
        origin_protocol_policy = "https-only"
        origin_ssl_protocols   = ["TLSv1.2"]
      }
    }
  }

  # Never cached; cookies and the headers it reads forwarded with the portal API's policy
  dynamic "ordered_cache_behavior" {
    for_each = var.bright && var.portal ? [1] : []
    content {
      path_pattern               = "/bright/api/*"
      target_origin_id           = "bright-api-dev"
      viewer_protocol_policy     = "https-only"
      allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = local.caching_disabled_policy
      origin_request_policy_id   = aws_cloudfront_origin_request_policy.portal_api_dev[0].id
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["site"].id

      function_association {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.dev_router.arn
      }
    }
  }

  # PhET's pinned sims, listed before /bright/sims/* so they get their own policy
  dynamic "ordered_cache_behavior" {
    for_each = var.bright ? [1] : []
    content {
      path_pattern               = "/bright/sims/phet/*"
      target_origin_id           = "s3-dev"
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = local.caching_optimized_policy
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["bright_phet"].id

      function_association {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.dev_router.arn
      }

      lambda_function_association {
        event_type   = "origin-response"
        lambda_arn   = aws_lambda_function.dev_not_found.qualified_arn
        include_body = false
      }
    }
  }
  # Bright's simulations, framed by Bright's Try view; listed before /bright* so they keep their own policy
  dynamic "ordered_cache_behavior" {
    for_each = var.bright ? [1] : []
    content {
      path_pattern               = "/bright/sims/*"
      target_origin_id           = "s3-dev"
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = local.caching_optimized_policy
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["bright_sims"].id

      function_association {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.dev_router.arn
      }

      lambda_function_association {
        event_type   = "origin-response"
        lambda_arn   = aws_lambda_function.dev_not_found.qualified_arn
        include_body = false
      }
    }
  }

  # Bright's app: the site's behavior with Bright's policy, after its API so /bright/api/* keeps its own
  dynamic "ordered_cache_behavior" {
    for_each = var.bright ? [1] : []
    content {
      path_pattern               = "/bright*"
      target_origin_id           = "s3-dev"
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = local.caching_optimized_policy
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["bright"].id

      function_association {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.dev_router.arn
      }

      lambda_function_association {
        event_type   = "origin-response"
        lambda_arn   = aws_lambda_function.dev_not_found.qualified_arn
        include_body = false
      }
    }
  }

  # --- 1NEON dev backend, when wired in ---

  dynamic "origin" {
    for_each = var.portal ? [1] : []
    content {
      origin_id                = "s3-1neon-app-dev"
      domain_name              = data.aws_ssm_parameter.portal["app_bucket_domain"].value
      origin_access_control_id = aws_cloudfront_origin_access_control.dev.id
    }
  }

  dynamic "origin" {
    for_each = var.portal ? [1] : []
    content {
      origin_id   = "1neon-api-dev"
      domain_name = data.aws_ssm_parameter.portal["api_domain"].value

      # The dev API refuses anything without it (origin lock, neon1-1NEON infra/modules/api)
      custom_header {
        name  = "x-origin-verify"
        value = data.aws_ssm_parameter.portal["origin_secret"].value
      }

      custom_origin_config {
        http_port              = 80
        https_port             = 443
        origin_protocol_policy = "https-only"
        origin_ssl_protocols   = ["TLSv1.2"]
      }
    }
  }

  # The portal's API: never cached, cookies and query strings forwarded
  dynamic "ordered_cache_behavior" {
    for_each = var.portal ? [1] : []
    content {
      path_pattern               = "/1NEON/api/*"
      target_origin_id           = "1neon-api-dev"
      viewer_protocol_policy     = "https-only"
      allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = local.caching_disabled_policy
      origin_request_policy_id   = aws_cloudfront_origin_request_policy.portal_api_dev[0].id
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["portal"].id

      function_association {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.dev_router.arn
      }
    }
  }

  # The portal app: static files, app routes rewritten to its shell by the router
  dynamic "ordered_cache_behavior" {
    for_each = var.portal ? [1] : []
    content {
      path_pattern               = "/1NEON*"
      target_origin_id           = "s3-1neon-app-dev"
      viewer_protocol_policy     = "redirect-to-https"
      allowed_methods            = ["GET", "HEAD"]
      cached_methods             = ["GET", "HEAD"]
      compress                   = true
      cache_policy_id            = local.caching_optimized_policy
      response_headers_policy_id = aws_cloudfront_response_headers_policy.dev["portal"].id

      function_association {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.dev_router.arn
      }

      lambda_function_association {
        event_type   = "origin-response"
        lambda_arn   = aws_lambda_function.dev_not_found.qualified_arn
        include_body = false
      }
    }
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  viewer_certificate {
    acm_certificate_arn      = data.aws_acm_certificate.site.arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}


# --- DNS: dev.neon1.tech and standby-dev.neon1.tech (A + AAAA) ---


resource "aws_route53_record" "dev" {
  for_each = toset(["A", "AAAA"])

  zone_id = var.zone_id
  name    = local.host
  type    = each.key

  alias {
    name                   = aws_cloudfront_distribution.dev.domain_name
    zone_id                = aws_cloudfront_distribution.dev.hosted_zone_id
    evaluate_target_health = false
  }
}


resource "aws_route53_record" "standby_dev" {
  for_each = toset(["A", "AAAA"])

  zone_id = var.zone_id
  name    = local.standby_host
  type    = each.key

  alias {
    name                   = aws_cloudfront_distribution.dev.domain_name
    zone_id                = aws_cloudfront_distribution.dev.hosted_zone_id
    evaluate_target_health = false
  }
}


# --- Values other stacks read (no remote-state coupling) ---


# The github stack scopes the dev deploy role to these; 1NEON's dev stack scopes its app bucket
# to the distribution
resource "aws_ssm_parameter" "dev" {
  for_each = {
    bucket           = aws_s3_bucket.dev.id
    store_arn        = aws_cloudfront_key_value_store.dev.arn
    distribution_id  = aws_cloudfront_distribution.dev.id
    distribution_arn = aws_cloudfront_distribution.dev.arn
  }
  name  = "/neon1-site/dev/${each.key}"
  type  = "String"
  value = each.value
}


# --- Cost: one alert for everything tagged Environment=dev (this stack and 1NEON's dev backend) ---
# Counts only once "Environment" is an active cost allocation tag (Billing > Cost allocation tags)


# The account's cost-alert topic, which also receives this budget's alerts
locals {
  cost_alert_topic = "arn:aws:sns:us-east-1:${data.aws_caller_identity.current.account_id}:neon1-cost-alerts"
}

# December 2026 is $60; later months are $5.
# AWS takes twelve planned months at a time: extend by November 2027. Amounts are written as AWS returns them ("5.0"), or
# every plan shows all twelve months removed and added back
locals {
  dev_month_usd = merge(
    { "2026-12" = "60.0" },
    { for m in range(1, 12) : format("2027-%02d", m) => "5.0" },
  )
}

resource "aws_budgets_budget" "dev" {
  name        = "neon1-dev"
  budget_type = "COST"
  time_unit   = "MONTHLY"

  dynamic "planned_limit" {
    for_each = local.dev_month_usd
    content {
      start_time = "${planned_limit.key}-01_00:00"
      amount     = planned_limit.value
      unit       = "USD"
    }
  }

  cost_filter {
    name   = "TagKeyValue"
    values = ["user:Environment$dev"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
    subscriber_sns_topic_arns  = [local.cost_alert_topic]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
    subscriber_sns_topic_arns  = [local.cost_alert_topic]
  }
}

# A day's dev spend, so a runaway test loop shows the next day instead of in the monthly total. Heavy
# deploy days run about $1.20. AWS updates billing a few times a day, so this can trail by up to a day
resource "aws_budgets_budget" "dev_daily" {
  name         = "neon1-dev-daily"
  budget_type  = "COST"
  limit_amount = "1.5"
  limit_unit   = "USD"
  time_unit    = "DAILY"

  cost_filter {
    name   = "TagKeyValue"
    values = ["user:Environment$dev"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
    subscriber_sns_topic_arns  = [local.cost_alert_topic]
  }
}
