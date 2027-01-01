# site/tests/guards.tftest.hcl - Offline plan check that the site origin stays private.
# Usage: terraform -chdir=site test


# Mocked policy documents, so the plan needs no AWS credentials
mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

# Keep the public content origin private; CloudFront is the only authorized reader.
run "site_bucket_blocks_public_access" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.site.block_public_acls,
      aws_s3_bucket_public_access_block.site.block_public_policy,
      aws_s3_bucket_public_access_block.site.ignore_public_acls,
      aws_s3_bucket_public_access_block.site.restrict_public_buckets,
    ])
    error_message = "The production site origin must block all public bucket access paths."
  }
}

# Off, the site deploys before bright's production stack exists and reads none of its parameters
run "bright_off" {
  command = plan

  variables {
    expected_account_id = "000000000000"
    bright              = false
  }

  assert {
    condition     = [for b in aws_cloudfront_distribution.site.ordered_cache_behavior : b.path_pattern if startswith(b.path_pattern, "/bright")] == ["/bright/maintenance.*", "/bright", "/bright/*"]
    error_message = "With bright off, its address must show the maintenance page and nothing else."
  }
}

# CloudFront takes the first matching behavior, so the narrower bright patterns must come first
run "bright_routes_in_order" {
  command = plan

  variables {
    expected_account_id = "000000000000"
    bright              = true
  }

  assert {
    condition = [for b in aws_cloudfront_distribution.site.ordered_cache_behavior : b.path_pattern if startswith(b.path_pattern, "/bright")] == [
      "/bright/api/*", "/bright/sims/phet/*", "/bright/sims/*", "/bright*",
    ]
    error_message = "bright's behaviors must run API, PhET sims, sims, then the app."
  }

  assert {
    condition     = one([for b in aws_cloudfront_distribution.site.ordered_cache_behavior : b.viewer_protocol_policy if b.path_pattern == "/bright/api/*"]) == "https-only"
    error_message = "bright's API must refuse plain HTTP."
  }
}

# Production and dev must send the 1NEON API the same headers, or a check that works on dev does nothing in
# production. The same list stands in both stacks' tests. CloudFront allows ten
run "portal_api_headers" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = toset(flatten([for c in aws_cloudfront_origin_request_policy.portal_api.headers_config : [for h in c.headers : h.items]])) == toset([
      "content-type", "origin", "sec-fetch-site", "stripe-signature", "user-agent", "x-1neon",
      "CloudFront-Viewer-Address", "CloudFront-Viewer-City", "CloudFront-Viewer-Country",
      "CloudFront-Viewer-Country-Region-Name",
    ])
    error_message = "The 1NEON API must receive these ten headers, in production and on dev."
  }
}

# Production and dev must send Neo the same headers too, or what works on dev may not in production
run "chat_api_headers" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = toset(flatten([for c in aws_cloudfront_origin_request_policy.chat.headers_config : [for h in c.headers : h.items]])) == toset([
      "accept-language", "content-type", "origin", "sec-ch-ua", "sec-fetch-site", "user-agent",
      "CloudFront-Viewer-Address", "CloudFront-Viewer-ASN", "CloudFront-Viewer-JA4-Fingerprint",
    ])
    error_message = "Neo must receive these nine headers, in production and on dev."
  }
}
