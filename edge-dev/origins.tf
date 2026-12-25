# edge-dev/origins.tf - APIs other stacks publish, and what CloudFront forwards to each.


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

# Only the consent receipt and the two headers the collector checks or reads
resource "aws_cloudfront_origin_request_policy" "amplify_dev" {
  name    = "neon1-amplify-api-dev"
  comment = "Visit counting on dev: the consent cookie, content type, and origin"

  cookies_config {
    cookie_behavior = "whitelist"
    cookies {
      items = ["amplify_consent"]
    }
  }

  headers_config {
    header_behavior = "whitelist"
    headers {
      items = ["content-type", "origin"]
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
# API Gateway answers only to its own name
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
      items = ["content-type", "stripe-signature", "user-agent", "x-1neon", "CloudFront-Viewer-Address"]
    }
  }

  query_strings_config {
    query_string_behavior = "all"
  }
}
