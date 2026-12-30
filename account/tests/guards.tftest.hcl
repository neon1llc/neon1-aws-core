# account/tests/guards.tftest.hcl - Offline plan checks for the audit bucket and the spend guards.
# Usage: terraform -chdir=account test


# Plans run offline, so the organization is stood in for
override_data {
  target = data.aws_organizations_organization.this
  values = {
    accounts = [{ id = "111111111111", name = "neon1-backup" }]
  }
}


# The audit bucket must stay private and encrypted with the account's managed S3 key.
run "audit_bucket_stays_private_and_encrypted" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.trail.block_public_acls,
      aws_s3_bucket_public_access_block.trail.block_public_policy,
      aws_s3_bucket_public_access_block.trail.ignore_public_acls,
      aws_s3_bucket_public_access_block.trail.restrict_public_buckets,
      one(one(aws_s3_bucket_server_side_encryption_configuration.trail.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256",
    ])
    error_message = "The audit trail bucket must block public access and use SSE-S3 encryption."
  }
}

# The spend block covers every way to call a model, and the budgets count models billed on their own lines.
run "bedrock_guard_covers_every_call_and_model" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([for a in ["bedrock:InvokeModelWithBidirectionalStream", "bedrock-mantle:CreateInference", "bedrock:Converse"] :
    contains(data.aws_iam_policy_document.bedrock_deny.statement[0].actions, a)])
    error_message = "The Bedrock deny must cover streaming and bedrock-mantle inference."
  }

  assert {
    condition = alltrue([for s in ["Amazon Bedrock", "Claude Sonnet 4.5 (Amazon Bedrock Edition)", "Claude Sonnet 4.6 (Amazon Bedrock Edition)"] :
    contains(one([for f in aws_budgets_budget.bedrock_monthly.cost_filter : f.values if f.name == "Service"]), s)])
    error_message = "The Bedrock budgets must count separately billed models."
  }
}

# Budgets alert on ordinary recurring spend and cap the separately scoped Bedrock use.
run "account_spend_guards_remain_bounded" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      aws_budgets_budget.account.limit_amount == "15",
      aws_budgets_budget.account.time_unit == "MONTHLY",
      aws_budgets_budget.bedrock_daily.limit_amount == "2",
      aws_budgets_budget.bedrock_daily.time_unit == "DAILY",
      aws_budgets_budget.bedrock_monthly.limit_amount == "25", # the shared AI ceiling, Pradeep 2026-12-22
      aws_budgets_budget.bedrock_monthly.time_unit == "MONTHLY",
      one(aws_budgets_budget_action.bedrock_deny.action_threshold).action_threshold_type == "PERCENTAGE",
      one(aws_budgets_budget_action.bedrock_deny.action_threshold).action_threshold_value == 100,
    ])
    error_message = "Account and Bedrock budgets must keep their configured dollar and time limits."
  }
}

# Development's spending has one definition, and a model call by hand is part of it
run "development_is_counted_once" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      aws_ce_cost_category.run_rate.default_value == "ongoing",
      length([for r in aws_ce_cost_category.run_rate.rule : r if r.value == "development"]) == 6,
      contains(one([for f in aws_budgets_budget.account.cost_filter : f.values if f.name == "CostCategory"]), "neon1-run-rate$ongoing"),
    ])
    error_message = "The $15 budget must count only what the cost category calls ongoing, with development sorted out of it."
  }
}

# Mocked policy documents, so every run plans without AWS credentials
mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
  # Identity Center (sso.tf): one instance, as the account has
  mock_data "aws_ssoadmin_instances" {
    defaults = {
      arns               = ["arn:aws:sso:::instance/ssoins-0000000000000000"]
      identity_store_ids = ["d-0000000000"]
    }
  }
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "000000000000"
    }
  }
}

# Model the pre-existing imported objects without calling AWS or attempting import through a mock.
override_resource {
  target = aws_s3_bucket.trail
  values = { id = "neon1-audit-trail" }
}

override_resource {
  target = aws_s3_bucket_ownership_controls.trail
  values = { id = "neon1-audit-trail" }
}

override_resource {
  target = aws_s3_bucket_public_access_block.trail
  values = { id = "neon1-audit-trail" }
}

override_resource {
  target = aws_s3_bucket_versioning.trail
  values = { id = "neon1-audit-trail" }
}

override_resource {
  target = aws_s3_bucket_server_side_encryption_configuration.trail
  values = { id = "neon1-audit-trail" }
}

override_resource {
  target = aws_s3_bucket_object_lock_configuration.trail
  values = { id = "neon1-audit-trail" }
}

override_resource {
  target = aws_s3_bucket_lifecycle_configuration.trail
  values = { id = "neon1-audit-trail" }
}

override_resource {
  target = aws_s3_bucket_policy.trail
  values = { id = "neon1-audit-trail" }
}

override_resource {
  target = aws_cloudtrail.account
  values = { id = "neon1-account-trail" }
}

override_resource {
  target = aws_budgets_budget.account
  values = { id = "neon1-account" }
}

override_resource {
  target = aws_ce_anomaly_subscription.services
  values = { id = "neon1-anomaly-subscription" }
}
