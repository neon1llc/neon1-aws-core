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
      # Planned months: December 2026 is $41 (raised 2026-12-25), every later month $5
      alltrue([for m, usd in local.dev_month_usd : usd == (m == "2026-12" ? "41.0" : "5.0")]),
      alltrue([for p in aws_budgets_budget.dev.planned_limit : p.unit == "USD"]),
      aws_budgets_budget.dev.time_unit == "MONTHLY",
    ])
    error_message = "The dev origin must stay private and its budget must remain a five-dollar monthly alert after December 2026."
  }
}

run "portal_monitoring_receives_edge_privacy_headers" {
  command = plan

  variables {
    expected_account_id = "000000000000"
    portal              = true
  }

  assert {
    condition = alltrue([
      contains(aws_cloudfront_origin_request_policy.portal_api_dev[0].headers_config[0].headers[0].items, "CloudFront-Viewer-Country"),
      contains(aws_cloudfront_origin_request_policy.portal_api_dev[0].headers_config[0].headers[0].items, "Sec-GPC"),
    ])
    error_message = "The portal edge policy must forward CloudFront's country and the visitor's GPC signal."
  }
}
