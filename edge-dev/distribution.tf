# edge-dev/distribution.tf - The dev distribution, shaped like the live one; every behavior runs the gate.


# CloudFront signs every request to the dev buckets
resource "aws_cloudfront_origin_access_control" "dev" {
  name                              = "neon1-dev-oac"
  description                       = "dev.neon1.tech signs requests to its private S3 origins."
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}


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

  # Fonts: the site's rules, plus admin may load them (headers.tf)
  ordered_cache_behavior {
    path_pattern               = "/fonts/*"
    target_origin_id           = "s3-dev"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.caching_optimized_policy
    response_headers_policy_id = aws_cloudfront_response_headers_policy.fonts.id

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
