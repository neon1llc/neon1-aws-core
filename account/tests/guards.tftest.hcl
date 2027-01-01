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
  mock_data "aws_cognito_user_pools" {
    defaults = {
      ids = ["us-east-1_Example1"]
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


# Daily work can't lift a record lock, change the backups, or open a function to the public; the keeper role can do the first two.
run "daily_role_leaves_records_and_backups_alone" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      for sid, actions in {
        RecordLocksStay     = ["s3:BypassGovernanceRetention"]
        BackupsStay         = ["backup:DeleteBackupPlan", "backup:UpdateBackupPlan", "backup:DeleteBackupSelection", "backup:DeleteRecoveryPoint"]
        NoFunctionAddresses = ["lambda:CreateFunctionUrlConfig"]
        NoOpenInvoke        = ["lambda:AddPermission"]
        } : alltrue([for a in actions : anytrue([
          for s in data.aws_iam_policy_document.operator.statement :
          s.sid == sid && s.effect == "Deny" && contains(s.actions, a) && contains(s.resources, "*")
      ])])
    ])
    error_message = "The daily role must be denied lock bypass, backup plan changes, function URLs, and open invoke permissions on every resource."
  }

  assert {
    condition = alltrue([
      anytrue([for s in data.aws_iam_policy_document.records_keeper.statement : s.effect == "Deny" && contains(s.actions, "s3:BypassGovernanceRetention") && contains(s.resources, "arn:aws:s3:::neon1-audit-trail/*")]),
      aws_iam_role.records_keeper.max_session_duration == 3600,
      !startswith(aws_iam_role.records_keeper.name, "neon1-"),
    ])
    error_message = "The keeper role must leave the audit trail alone, last an hour, and sit outside the names daily work can edit."
  }
}

# The security emails must be deliverable, and daily work must not be able to quiet them.
run "security_emails_arrive_and_stay_on" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_kms_key.cost_alerts.policy).Statement :
      !can(s.Condition) if s.Sid == "EventsPublish"
    ])
    error_message = "EventBridge's use of the alert key must carry no condition: AWS doesn't support one for encrypted topics, and events would be dropped."
  }

  assert {
    condition = alltrue([
      for sid, actions in {
        SecurityTopicStays = ["sns:Unsubscribe", "sns:SetSubscriptionAttributes", "sns:SetTopicAttributes", "sns:PutDataProtectionPolicy"]
        AlertKeyStays      = ["kms:PutKeyPolicy", "kms:DisableKey", "kms:ScheduleKeyDeletion"]
        AlertKeyNameStays  = ["kms:UpdateAlias", "kms:DeleteAlias"]
        } : alltrue([for a in actions : anytrue([
          for s in data.aws_iam_policy_document.operator.statement : s.sid == sid && s.effect == "Deny" && contains(s.actions, a)
      ])])
    ])
    error_message = "The daily role must be denied changes to the security topic, its subscriptions, and the key behind it."
  }

  assert {
    condition = alltrue([
      for name in ["access", "alerts", "anyone", "machines", "records", "keeper"] :
      aws_cloudwatch_metric_alarm.rule_undelivered[name].metric_name == "FailedInvocations" &&
      startswith(aws_cloudwatch_metric_alarm.rule_undelivered[name].alarm_name, "neon1-") &&
      endswith(aws_cloudwatch_metric_alarm.rule_undelivered[name].alarm_name, "-alert-failing")
    ])
    error_message = "Each security rule needs an alarm on undelivered events, named so the topic accepts it."
  }
}

# A new role that anyone outside this account's own services may use is emailed, however its trust names them, and so is a
# night with no backup at all, which no failed job would ever report.
run "new_ways_in_and_missing_backups_are_emailed" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition     = length(setsubtract(["*\"AWS\"*", "*\"Federated\"*", "*\"\\*\"*", "*rolesanywhere.amazonaws.com*", "*credentials.iot.amazonaws.com*"], concat(local.open_trusts, [local.everyone_trust], local.machine_trusts))) == 0
    error_message = "A role trusted by another AWS identity, by an outside sign-in provider, by machines outside AWS, or by everyone must be emailed."
  }

  # The lists above mean nothing unless the rule itself carries them
  assert {
    condition = alltrue([
      anytrue([for part in local.keeper_watch : part.source == ["aws.cognito-idp"] && toset(part.detail.eventName) == toset(local.signin_changes)]),
      anytrue([for part in local.keeper_watch : part.source == ["aws.iam"] && length(part.detail.requestParameters.assumeRolePolicyDocument) == length(local.open_trusts)]),
      length(jsonencode(local.keeper_watch)) < 1750,
    ])
    error_message = "The keeper rule must hold every sign-in change and both of its open trusts, within EventBridge's pattern size."
  }

  # AWS refuses a longer pattern at apply time, not in a plan
  assert {
    condition     = alltrue([for rule in local.security_rules : length(jsonencode(rule)) <= 2048])
    error_message = "Each security rule must fit EventBridge's 2,048 characters. Split one that doesn't."
  }

  # Nor does a plan say when a pattern is too complex. AWS took two that begin with a star in one rule, and refused three
  assert {
    condition     = alltrue([for rule in concat(values(local.security_rules), [local.keeper_watch]) : length(regexall("\"wildcard\":\"\\*", jsonencode(rule))) <= 2])
    error_message = "A security rule may hold at most two patterns that begin with a star. Match from the start, or give one a rule of its own."
  }

  assert {
    condition     = toset(flatten([for name in ["anyone", "machines"] : [for trust in local.security_rules[name].detail.requestParameters.assumeRolePolicyDocument : trust.wildcard]])) == toset(concat([local.everyone_trust], local.machine_trusts))
    error_message = "A new role that everyone or machines outside AWS may use must be emailed."
  }

  assert {
    condition = alltrue([
      aws_cloudwatch_metric_alarm.backup_missing.namespace == "AWS/Backup",
      aws_cloudwatch_metric_alarm.backup_missing.metric_name == "NumberOfBackupJobsCompleted",
      aws_cloudwatch_metric_alarm.backup_missing.dimensions == tomap({ BackupVaultName = "neon1-backup" }),
      aws_cloudwatch_metric_alarm.backup_missing.treat_missing_data == "breaching",
      aws_cloudwatch_metric_alarm.backup_missing.period * aws_cloudwatch_metric_alarm.backup_missing.evaluation_periods > 86400,
    ])
    error_message = "A day with no finished backup must set off an alarm, whether the count is zero or never arrives."
  }

  # The app itself makes, reads, and signs out people, so only what it never does is listed
  assert {
    condition = alltrue([
      alltrue([for e in ["UpdateUserPool", "UpdateUserPoolClient", "SetUserPoolMfaConfig", "AdminSetUserPassword", "AdminResetUserPassword", "AdminLinkProviderForUser", "DeleteIdentityProvider", "UpdateUserPoolDomain", "AdminUpdateUserAttributes"] : contains(local.signin_changes, e)]),
      length(setintersection(local.signin_changes, ["AdminCreateUser", "AdminDeleteUser", "AdminSetUserMFAPreference", "AdminUserGlobalSignOut", "AdminAddUserToGroup"])) == 0,
      data.aws_cognito_user_pools.portal_prod.name == "1neon-prod",
    ])
    error_message = "A change to how people sign in to the production portals must be emailed, and the app's own daily calls must not."
  }
}

# The hourly check must take the alarms' own road, and giving the topic a policy must not shut this account's alarms out
run "hourly_check_takes_the_alarms_road" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      aws_cloudwatch_event_rule.alert_path_check.schedule_expression == "rate(1 hour)",
      jsondecode(aws_cloudwatch_event_target.alert_path_check.input) == { checkIn = true },
      aws_sns_topic_subscription.uptime_alert.protocol == "lambda",
    ])
    error_message = "Every hour a check must be published to the uptime topic, which hands it to the uptime function."
  }
}

# One bad run sends nothing and isn't run again, and a check that stopped emails.
run "product_check_stays_quiet_on_one_bad_run" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue([
      aws_lambda_function_event_invoke_config.product_check.maximum_retry_attempts == 0,
      aws_cloudwatch_metric_alarm.product_check.evaluation_periods == 3,
      aws_cloudwatch_metric_alarm.product_check.datapoints_to_alarm == 2,
      aws_cloudwatch_metric_alarm.product_check.threshold == 1,
      aws_cloudwatch_metric_alarm.product_check.treat_missing_data == "notBreaching",
    ])
    error_message = "The product check alarms on two failed runs of three, with no retries."
  }

  assert {
    condition = alltrue([
      aws_cloudwatch_metric_alarm.product_check_missing.metric_name == "Invocations",
      aws_cloudwatch_metric_alarm.product_check_missing.treat_missing_data == "breaching",
      length(aws_cloudwatch_metric_alarm.product_check_missing.alarm_actions) == 1,
    ])
    error_message = "A product check that stopped running must set off an alarm."
  }
}

# Terraform's state keeps its earlier versions and is in the daily backup, with what was there before
run "state_is_versioned_and_backed_up" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition     = one(aws_s3_bucket_versioning.tfstate.versioning_configuration).status == "Enabled" && aws_s3_bucket_versioning.tfstate.bucket == "neon1-tfstate"
    error_message = "The state bucket must keep earlier versions."
  }

  assert {
    condition     = length(local.backed_up) == 4 && length(local.backed_up_more) == 5 && contains(local.backed_up_more, "arn:aws:s3:::neon1-tfstate")
    error_message = "The daily backup must hold the state bucket and the eight production stores."
  }
}

# The daily check reads settings and the seven states, never a stored parameter's value or a record, and can change nothing but its memory.
run "daily_check_reads_no_more_than_it_compares" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition = alltrue(flatten([for s in data.aws_iam_policy_document.drift.statement : [for a in s.actions :
      can(regex("^[a-z0-9-]+:(Get|List|Describe|View|GET)", a)) || contains(["Memory", "Log", "Email", "EmailKey"], s.sid)
    ]]))
    error_message = "Outside its memory, log, and email, the daily check may only read."
  }

  assert {
    condition = length(setintersection(flatten(data.aws_iam_policy_document.drift.statement[*].actions), [
      "ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath", "ssm:GetParameterHistory", "secretsmanager:GetSecretValue",
      "dynamodb:GetItem", "dynamodb:Query", "dynamodb:Scan", "logs:GetLogEvents", "logs:FilterLogEvents", "cognito-idp:ListUsers", "cognito-idp:DescribeIdentityProvider",
    ])) == 0 && !anytrue([for a in flatten(data.aws_iam_policy_document.drift.statement[*].actions) : strcontains(a, "*") && !contains(["s3:GetBucket*", "kms:GenerateDataKey*"], a)])
    error_message = "The daily check may read no stored value, record, log, or person, and no action by pattern."
  }

  assert {
    condition = alltrue([for s in data.aws_iam_policy_document.drift.statement : alltrue([for r in s.resources : can(regex("neon1-tfstate/([a-z0-9-]+/prod/terraform.tfstate|drift/memory.json)$", r))])
    if contains(s.actions, "s3:GetObject")])
    error_message = "The only objects the daily check opens are the products' production states and its own memory."
  }

  assert {
    condition = alltrue([for s in data.aws_iam_policy_document.drift.statement : !contains(s.resources, "*") && alltrue([for r in s.resources : r != "arn:aws:s3:::*"])
    if anytrue([for a in s.actions : startswith(a, "s3:") || startswith(a, "lambda:GetFunction") || contains(["kms:DescribeKey", "cognito-idp:DescribeUserPoolClient"], a)])])
    error_message = "Buckets, functions, keys, and sign-in clients are read by name only."
  }

  assert {
    condition     = jsondecode(aws_iam_role.drift.assume_role_policy).Statement[0].Principal == { Service = "lambda.amazonaws.com" } && length(jsondecode(aws_iam_role.drift.assume_role_policy).Statement) == 1
    error_message = "Only Lambda may take the daily check's role."
  }
}
