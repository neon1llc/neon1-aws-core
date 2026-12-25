# site/distribution.tf - The CloudFront distribution and its signed access to the buckets.


# --- CDN ---


# CloudFront signs every origin request, so the buckets stay private
resource "aws_cloudfront_origin_access_control" "site" {
  name                              = "neon1-website-oac"
  description                       = "Allows CloudFront to sign requests to the private S3 origin using SigV4."
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# One distribution for the site and the portal, HTTP/2 and HTTP/3, IPv4 and IPv6
resource "aws_cloudfront_distribution" "site" {
  enabled             = true
  comment             = "neon1 website distribution — S3 private origin behind CloudFront"
  default_root_object = "index.html"
  price_class         = "PriceClass_100" # US/EU edges: cheapest tier that fits the audience
  aliases             = [var.domain, local.www, local.mta_sts, local.standby]
  is_ipv6_enabled     = true
  http_version        = "http2" # HTTP/2 only: HTTP/3 was linked to DuckDuckGo on iPhone reporting "network connection was lost", and visitors see no difference

  # Marketing site: the private website bucket
  # The portal's app bucket, reached through the same origin access control
  origin {
    origin_id                = "s3-website-origin"
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  # Everything not matched below is the marketing site
  default_cache_behavior {
    target_origin_id           = "s3-website-origin"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_optimized_policy
    response_headers_policy_id = aws_cloudfront_response_headers_policy.site.id

    # www redirects to the apex; unknown page paths get the not-found page
    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.site_router.arn
    }

    # S3's errors never reach a visitor (not-found.tf)
    lambda_function_association {
      event_type   = "origin-response"
      lambda_arn   = aws_lambda_function.not_found.qualified_arn
      include_body = false
    }
  }

  # --- 1NEON portal at /1NEON (resources owned by the neon1llc/neon1-1NEON repo) ---

  # The portal's HTTP API, over HTTPS only
  origin {
    origin_id                = "s3-1neon-app"
    domain_name              = data.aws_ssm_parameter.portal["app_bucket_domain"].value
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  # CloudFront adds the portal's secret header too, so its API refuses anything that skips neon1.tech
  origin {
    origin_id   = "1neon-api"
    domain_name = data.aws_ssm_parameter.portal["api_domain"].value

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

  # The assistant's HTTP API. CloudFront adds the secret header the function checks, so the
  # API only answers through neon1.tech and its per-visitor caps can't be bypassed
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

  # Assistant API: never cached; only the body type and the viewer's address reach it
  ordered_cache_behavior {
    path_pattern               = "/chat/api/*"
    target_origin_id           = "neon1-chat-api"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_disabled_policy
    origin_request_policy_id   = aws_cloudfront_origin_request_policy.chat.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.site.id

    # 503 while the standby switch is on
    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.standby_guard.arn
    }
  }

  # Visit counting (neon1-amplify prod). CloudFront adds the secret header the collector checks, so
  # it only answers through neon1.tech
  origin {
    origin_id   = "neon1-amplify-api"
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

  # Visit counting: never cached; only the consent receipt, the body type, and the page's origin reach it
  ordered_cache_behavior {
    path_pattern               = "/amplify/v1/*"
    target_origin_id           = "neon1-amplify-api"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_disabled_policy
    origin_request_policy_id   = aws_cloudfront_origin_request_policy.amplify.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.site.id

    # Only the two public routes, under the API's /v1 path; 503 while the standby switch is on
    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.amplify_path.arn
    }
  }

  # API first: never cached, every method, cookies and query strings forwarded
  ordered_cache_behavior {
    path_pattern               = "/1NEON/api/*"
    target_origin_id           = "1neon-api"
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_disabled_policy
    origin_request_policy_id   = aws_cloudfront_origin_request_policy.portal_api.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.portal.id

    # 503 while the standby switch is on
    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.standby_guard.arn
    }
  }

  # The portal app: cached static files, app routes rewritten to its shell
  ordered_cache_behavior {
    path_pattern               = "/1NEON*"
    target_origin_id           = "s3-1neon-app"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_optimized_policy
    response_headers_policy_id = aws_cloudfront_response_headers_policy.portal.id

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.portal_router.arn
    }

    lambda_function_association {
      event_type   = "origin-response"
      lambda_arn   = aws_lambda_function.not_found.qualified_arn
      include_body = false
    }
  }

  # No geographic limits; TLS 1.2 or later with the validated certificate
  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.site.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}
