# site/origins.tf - The APIs behind neon1.tech: where each one is, the secret header it needs, and what CloudFront passes on.


# Published by the neon1-chat repo's Terraform (infra/). Apply that stack first
data "aws_ssm_parameter" "chat" {
  for_each = toset(["api_domain", "origin_secret"])
  name     = "/neon1-chat/prod/${each.key}"
}


# The assistant needs no query strings, and only the two cookies that say this browser proved an email address,
# so someone who did that for the human check isn't asked its puzzle again. The viewer's address feeds its rate
# limit, and sec-fetch-site lets it refuse a call that another site's page starts. None of these is part of a
# cache key: the route is never cached
resource "aws_cloudfront_origin_request_policy" "chat" {
  name    = "neon1-chat-api"
  comment = "Content type, calling site, viewer address, and the proven-email cookies for the neon1.tech assistant"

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


# Written by hand after the neon1-amplify prod stack is applied (its runbook): the API's domain and the
# secret header the collector requires. Apply that stack and write both first
data "aws_ssm_parameter" "amplify" {
  for_each = toset(["api_domain", "origin-secret"])
  name     = "/neon1-amplify/prod/${each.key}"
}


# The consent and privacy choice cookies, what the collector checks, and what CloudFront knows about the request: address,
# place, network, and TLS fingerprint. Ten headers is CloudFront's limit
resource "aws_cloudfront_origin_request_policy" "amplify" {
  name    = "neon1-amplify-api"
  comment = "Visitor monitoring: choice cookies, request headers, and viewer location"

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
        "content-type", "origin", "user-agent", "sec-gpc", "cloudfront-viewer-address",
        "cloudfront-viewer-country", "cloudfront-viewer-country-region-name", "cloudfront-viewer-city",
        "cloudfront-viewer-asn", "cloudfront-viewer-ja4-fingerprint",
      ]
    }
  }

  query_strings_config {
    query_string_behavior = "none"
  }
}


# Published by the neon1-1NEON repo's Terraform (infra/envs/prod). Apply that stack first
data "aws_ssm_parameter" "portal" {
  for_each = toset(["app_bucket_domain", "api_domain", "origin_secret"])
  name     = "/1neon/prod/${each.key}"
}


# The portal API's request policy: every cookie and query string, the few headers the API reads, and
# CloudFront's own viewer address, which CloudFront always sets itself, so a caller can't choose the
# address the sign-up and contact limits and signature records see. The Host header stays out, since
# API Gateway answers only to its own name. Production and dev send the same ten (CloudFront's limit): the
# API refuses a form sent from another site by origin and sec-fetch-site, and names a sign-in's rough place
resource "aws_cloudfront_origin_request_policy" "portal_api" {
  name    = "neon1-1neon-api"
  comment = "1NEON API: cookies, query strings, the headers it reads, and the viewer address"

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
