# edge-dev/tests/guards.tftest.hcl - Offline plan check that the dev origin stays private and its budget small.
# Usage: terraform -chdir=edge-dev test


# Mocked lookups, so the plan needs no AWS credentials
mock_provider "aws" {
  mock_data "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:000000000000:certificate/00000000-0000-0000-0000-000000000000"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "000000000000"
    }
  }

  mock_data "aws_cognito_user_pools" {
    defaults = {
      ids = ["us-east-1_MockPool"]
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_ssm_parameter" {
    defaults = {
      value = "mock-value"
    }
  }

  mock_data "aws_cloudfront_origin_request_policy" {
    defaults = {
      id = "mock-origin-request-policy"
    }
  }
}

# The dev origin remains private and its budget stays a low monthly alert.
run "dev_bucket_and_budget_stay_bounded" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.dev.block_public_acls,
      aws_s3_bucket_public_access_block.dev.block_public_policy,
      aws_s3_bucket_public_access_block.dev.ignore_public_acls,
      aws_s3_bucket_public_access_block.dev.restrict_public_buckets,
      # Planned months: the two raised ones, then $5 each, twelve in all
      alltrue([for m, usd in local.dev_month_usd : usd == lookup({ "2026-12" = "60.0", "2027-01" = "30.0" }, m, "5.0")]),
      length(local.dev_month_usd) == 12,
      alltrue([for p in aws_budgets_budget.dev.planned_limit : p.unit == "USD"]),
      # The same definition of development the $15 budget leaves out
      alltrue([for b in [aws_budgets_budget.dev, aws_budgets_budget.dev_daily] : contains(one([for f in b.cost_filter : f.values if f.name == "CostCategory"]), "neon1-run-rate$development")]),
      aws_budgets_budget.dev.time_unit == "MONTHLY",
    ])
    error_message = "The dev origin must stay private and its budget must remain a five-dollar monthly alert after January 2027."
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
    condition = toset(flatten([for c in aws_cloudfront_origin_request_policy.portal_api_dev[0].headers_config : [for h in c.headers : h.items]])) == toset([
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
    condition = toset(flatten([for c in aws_cloudfront_origin_request_policy.chat_dev.headers_config : [for h in c.headers : h.items]])) == toset([
      "accept-language", "content-type", "origin", "sec-ch-ua", "sec-fetch-site", "user-agent",
      "CloudFront-Viewer-Address", "CloudFront-Viewer-ASN", "CloudFront-Viewer-JA4-Fingerprint",
    ])
    error_message = "Neo must receive these nine headers, in production and on dev."
  }
}
