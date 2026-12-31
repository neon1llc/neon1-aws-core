# edge-dev/origins.tf - What dev reads from other stacks: the live certificate, each dev API and its secret header, and what CloudFront passes on.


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


# The assistant's request policy on dev: the live site's (site/origins.tf), kept here so a change is tried on dev
# before it is applied to the live one
resource "aws_cloudfront_origin_request_policy" "chat_dev" {
  name    = "neon1-chat-api-dev"
  comment = "The assistant on dev: content type, calling site, viewer address, and the proven-email cookies"

  cookies_config {
    cookie_behavior = "whitelist"
    cookies {
      items = ["__Host-neon1_clear", "__Host-neon1_pass"]
    }
  }

  headers_config {
    header_behavior = "whitelist"
    headers {
      items = [
        "accept-language", "content-type", "origin", "sec-ch-ua", "sec-fetch-site", "user-agent",
        "CloudFront-Viewer-Address", "CloudFront-Viewer-ASN", "CloudFront-Viewer-JA4-Fingerprint",
      ]
    }
  }

  query_strings_config {
    query_string_behavior = "none"
  }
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


# CloudFront signs every request to the dev buckets
resource "aws_cloudfront_origin_access_control" "dev" {
  name                              = "neon1-dev-oac"
  description                       = "dev.neon1.tech signs requests to its private S3 origins."
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}
