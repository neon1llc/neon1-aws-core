# dev-guard/main.tf - Watches what dev costs. A function estimates today's spend from usage counts every five
# minutes and alerts the phone. Nothing here stops dev by itself; make dev-stop does, by hand. Production roles,
# rules, and data are never named here.


locals {
  account = var.expected_account_id
  notify  = "neon1-notify-prod"

  # Every dev role: apps, deployers, and the machine sign-in the test replayer uses. make dev-guard-check
  # fails when a dev role is missing. The guard's own roles and the spending meter's are left out, or a stop
  # couldn't be lifted. Last checked against the account on 2026-12-31
  roles = [
    "1neon-dev-after-report", "1neon-dev-api", "1neon-dev-audit-copy", "1neon-dev-auth-trigger", "1neon-dev-machine-auth",
    "bright-dev-api", "bright-dev-malware-scan",
    "neon1-admin-dev-gate", "neon1-admin-dev-keys", "neon1-admin-dev-lambda", "neon1-admin-dev-lock",
    "neon1-admin-dev-not-found", "neon1-admin-dev-signin-forward",
    "neon1-amplify-dev-analyze", "neon1-amplify-dev-api", "neon1-amplify-dev-enrich-bot", "neon1-amplify-dev-enrich-device",
    "neon1-amplify-dev-enrich-network", "neon1-amplify-dev-enrich-tor", "neon1-amplify-dev-insights", "neon1-amplify-dev-lifecycle",
    "neon1-amplify-dev-lineage", "neon1-amplify-dev-lists", "neon1-amplify-dev-merge", "neon1-amplify-dev-pending",
    "neon1-amplify-dev-pipeline", "neon1-amplify-dev-pipeline-schedule", "neon1-amplify-dev-security",
    "neon1-azure-copy-dev", "neon1-azure-copy-dev-schedule",
    "neon1-chat-dev",
    "neon1-dev-auth", "neon1-dev-not-found",
    "neon1-notify-dev", "neon1-notify-dev-inbound",
    "neon1-verify-dev",
    "github-1neon-dev-deploy", "github-neon1-site-dev-deploy",
    "github-bright-dev-deploy", "github-neon1-admin-dev-deploy", "github-neon1-amplify-dev-deploy", "github-neon1-chat-dev-deploy",
    "github-neon1-notify-dev-deploy", "github-neon1-verify-dev-deploy",
  ]

  # Every dev rule that runs on a timer. Rules that wait for a security event (neon1-admin-dev-security*) cost
  # nothing until one happens, and stay on
  rules = [
    "1neon-dev-outbox", "bright-dev-digest", "bright-dev-retention",
    "neon1-admin-dev-daily", "neon1-admin-dev-leads", "neon1-admin-dev-token",
    "neon1-amplify-dev-growth-daily", "neon1-amplify-dev-growth-send", "neon1-amplify-dev-insights", "neon1-amplify-dev-lists",
    "neon1-amplify-dev-pipeline-rebuild", "neon1-amplify-dev-raw-expiration", "neon1-amplify-dev-security",
    "neon1-verify-dev-refresh",
  ]

  tables = [
    "1neon-dev", "bright-dev", "neon1-admin-dev-auth", "neon1-admin-dev-snapshots", "neon1-amplify-dev", "neon1-chat-dev",
    "neon1-credits-dev", "neon1-notify-dev", "neon1-signup-guard-dev", "neon1-verify-dev",
  ]

  # Each table's global secondary indexes, which AWS counts apart from the table
  indexes = {
    "1neon-dev"         = ["GSI1", "GSI2"]
    "bright-dev"        = ["gsi1"]
    "neon1-amplify-dev" = ["day-index", "expiry-index"]
    "neon1-credits-dev" = ["gsi1"]
  }

  # Function memory in MB, for its compute cost. Each function, table, and index is two metric reads
  # every five minutes: about 970,000 a month in all, just inside CloudWatch's free million
  functions = {
    "1neon-dev-api"                   = 1024, "1neon-dev-auth-trigger" = 512, "1neon-dev-machine-auth" = 256
    "1neon-dev-after-report"          = 512, "1neon-dev-audit-copy" = 256
    "1neon-dev-worker"                = 1024, "1neon-dev-erased" = 1024, "bright-dev-api" = 1024, "bright-dev-worker" = 1024
    "neon1-admin-dev"                 = 1024, "neon1-admin-dev-gate" = 1024, "neon1-admin-dev-keys" = 1024, "neon1-admin-dev-lock" = 512
    "neon1-admin-dev-not-found"       = 128
    "neon1-amplify-dev-analyze"       = 512, "neon1-amplify-dev-api" = 256, "neon1-amplify-dev-enrich-bot" = 256
    "neon1-amplify-dev-enrich-device" = 256, "neon1-amplify-dev-enrich-network" = 512, "neon1-amplify-dev-enrich-tor" = 256
    "neon1-amplify-dev-insights"      = 512, "neon1-amplify-dev-lifecycle" = 128, "neon1-amplify-dev-lineage" = 256
    "neon1-amplify-dev-lists"         = 512, "neon1-amplify-dev-merge" = 256, "neon1-amplify-dev-pending" = 256, "neon1-amplify-dev-security" = 512
    "neon1-azure-copy-dev"            = 3008
    "neon1-chat-dev"                  = 256
    "neon1-dev-auth"                  = 512, "neon1-dev-not-found" = 128
    "neon1-notify-dev"                = 256, "neon1-notify-dev-inbound" = 256
    "neon1-verify-dev"                = 256, "neon1-verify-dev-refresh" = 512
  }

  apis          = ["1neon-dev", "bright-dev-api", "neon1-amplify-dev", "neon1-admin-dev", "neon1-chat-dev"]
  distributions = ["E3UUHHM5P1UB1A", "EJB358PQGN655"]

  # Who test scripts run as: the admin user, and the role daily work uses (account/sso.tf)
  operator      = "break-glass-admin"
  operator_role = "daily-operator"
  state         = "/neon1/dev-guard/state"
  budget        = "neon1-dev"

  role_arn = "arn:aws:iam::${local.account}:role/"
  rule_arn = "arn:aws:events:us-east-1:${local.account}:rule/"
}

data "aws_apigatewayv2_apis" "dev" {
  for_each = toset(local.apis)
  name     = each.key
}


# --- What a stop by hand denies ---


# Dev roles lose everything until the stop is lifted
resource "aws_iam_policy" "app" {
  name        = "neon1-dev-spend-stop"
  description = "Dev was stopped by hand. Lift with make dev-lift in neon1-aws-core."
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Sid = "DevStopped", Effect = "Deny", Action = "*", Resource = "*" }]
  })
}

# The operator loses only dev's data and functions, and can still lift the stop
resource "aws_iam_policy" "operator" {
  name        = "neon1-dev-spend-stop-operator"
  description = "Dev was stopped by hand. Lift with make dev-lift in neon1-aws-core."
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Sid = "DevTables", Effect = "Deny", Action = "dynamodb:*Item", Resource = [for t in local.tables : "arn:aws:dynamodb:us-east-1:${local.account}:table/${t}*"] },
      { Sid = "DevReads", Effect = "Deny", Action = ["dynamodb:Query", "dynamodb:Scan", "dynamodb:PartiQL*"], Resource = [for t in local.tables : "arn:aws:dynamodb:us-east-1:${local.account}:table/${t}*"] },
      { Sid = "DevFunctions", Effect = "Deny", Action = "lambda:InvokeFunction", Resource = [for f, _ in local.functions : "arn:aws:lambda:us-east-1:${local.account}:function:${f}*"] },
      { Sid = "DevUploads", Effect = "Deny", Action = "s3:PutObject", Resource = ["arn:aws:s3:::neon1-site-dev/*", "arn:aws:s3:::neon1-1neon-*-dev/*", "arn:aws:s3:::bright-dev-*/*", "arn:aws:s3:::neon1-admin-dev-*/*"] },
    ]
  })
}


# --- The five-minute guard ---


# Which alerts went out today, whether dev is stopped, and what a stop paused. The function writes it
resource "aws_ssm_parameter" "state" {
  name  = local.state
  type  = "String"
  value = jsonencode({ day = "", told = [], paused = [], stopped = false })
  lifecycle {
    ignore_changes = [value]
  }
}

data "archive_file" "guard" {
  type        = "zip"
  output_path = "${path.module}/.terraform/dev-guard.zip"
  # What it watches and stops ships with its code: the lists grow, and a function's settings hold only 4 KB
  source {
    filename = "lists.json"
    content = jsonencode({
      tables        = local.tables
      indexes       = local.indexes
      functions     = local.functions
      distributions = local.distributions
      roles         = local.roles
      rules         = local.rules
    })
  }
  dynamic "source" {
    for_each = toset(["index.mjs", "estimate.mjs", "budgets.mjs", "pool.mjs", "stop.mjs"])
    content {
      filename = source.value
      content  = file("${path.module}/lambda/${source.value}")
    }
  }
}

resource "aws_cloudwatch_log_group" "guard" {
  name              = "/aws/lambda/neon1-dev-guard"
  retention_in_days = 14
}

# The guard function and the role it runs as
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "guard" {
  name               = "neon1-dev-guard"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

# It can attach or detach only the two stop policies, only on the named dev identities
data "aws_iam_policy_document" "guard" {
  statement {
    actions   = ["cloudwatch:GetMetricStatistics"]
    resources = ["*"]
  }
  # The month's bill for dev, from its budget (edge-dev)
  statement {
    actions   = ["budgets:ViewBudget"]
    resources = ["arn:aws:budgets::${local.account}:budget/${local.budget}"]
  }
  statement {
    actions   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
    resources = [for r in concat(local.roles, [aws_iam_role.canary.name]) : "${local.role_arn}${r}"]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = [aws_iam_policy.app.arn]
    }
  }
  statement {
    actions   = ["iam:AttachUserPolicy", "iam:DetachUserPolicy"]
    resources = ["arn:aws:iam::${local.account}:user/${local.operator}"]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = [aws_iam_policy.operator.arn]
    }
  }
  statement {
    actions   = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
    resources = ["${local.role_arn}${local.operator_role}"]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = [aws_iam_policy.operator.arn]
    }
  }
  statement {
    actions   = ["iam:ListAttachedRolePolicies"]
    resources = ["${local.role_arn}${local.roles[0]}", aws_iam_role.canary.arn]
  }
  statement {
    actions   = ["events:DescribeRule", "events:DisableRule", "events:EnableRule"]
    resources = [for r in concat(local.rules, [aws_cloudwatch_event_rule.canary.name]) : "${local.rule_arn}${r}"]
  }
  # The owner's additions raise the month's alert, and admin shows the estimate
  statement {
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem"]
    resources = [aws_dynamodb_table.budgets.arn]
  }
  # Free AI use is counted in the credit ledger's pool rows; no account's rows are readable
  statement {
    actions   = ["dynamodb:GetItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-credits-dev"]
    condition {
      test     = "ForAllValues:StringEquals"
      variable = "dynamodb:LeadingKeys"
      values   = ["CPOOL"]
    }
  }
  statement {
    actions   = ["ssm:GetParameter", "ssm:PutParameter"]
    resources = [aws_ssm_parameter.state.arn]
  }
  statement {
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:${local.notify}"]
  }
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.guard.arn}:*"]
  }
}

resource "aws_iam_role_policy" "guard" {
  name   = "neon1-dev-guard"
  role   = aws_iam_role.guard.id
  policy = data.aws_iam_policy_document.guard.json
}

resource "aws_lambda_function" "guard" {
  function_name    = "neon1-dev-guard"
  role             = aws_iam_role.guard.arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = "index.handler"
  filename         = data.archive_file.guard.output_path
  source_code_hash = data.archive_file.guard.output_base64sha256
  memory_size      = 256
  timeout          = 60

  environment {
    variables = {
      LISTS = "lists.json"
      CONFIG = jsonencode({
        apis         = [for a in local.apis : one(data.aws_apigatewayv2_apis.dev[a].ids)]
        operator     = local.operator
        operatorRole = local.operator_role
        denyApp      = aws_iam_policy.app.arn
        denyOperator = aws_iam_policy.operator.arn
        canary       = { role = aws_iam_role.canary.name, rule = aws_cloudwatch_event_rule.canary.name }
        state        = local.state
        notify       = local.notify
        account      = local.account
        budget       = local.budget
        day          = var.day_alerts_usd
        month        = var.month_alert_usd
        meter        = aws_dynamodb_table.budgets.name
        devBudgets   = [for id, b in local.budgets : [id, b.limit] if b.dev]
        credits      = "neon1-credits-dev"
        admin        = "https://admin-dev.neon1.tech/#financials"
        pools        = [for id, b in local.budgets : [id, b.name, b.limit] if b.pool]
      })
    }
  }

  depends_on = [aws_cloudwatch_log_group.guard, aws_iam_role_policy.guard]
}

# Runs every five minutes, and at once when dev's table-read alarm fires
resource "aws_cloudwatch_event_rule" "guard" {
  for_each = {
    schedule = { schedule = "rate(5 minutes)", pattern = null }
    alarm = {
      schedule = null
      pattern = jsonencode({
        source      = ["aws.cloudwatch"]
        detail-type = ["CloudWatch Alarm State Change"]
        detail      = { alarmName = ["1neon-dev-table-reads"], state = { value = ["ALARM"] } }
      })
    }
  }
  name                = "neon1-dev-guard-${each.key}"
  schedule_expression = each.value.schedule
  event_pattern       = each.value.pattern
}

resource "aws_cloudwatch_event_target" "guard" {
  for_each = aws_cloudwatch_event_rule.guard
  rule     = each.value.name
  arn      = aws_lambda_function.guard.arn
  input    = "{}"
}

resource "aws_lambda_permission" "guard" {
  for_each      = aws_cloudwatch_event_rule.guard
  statement_id  = "AllowRule-${each.key}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.guard.function_name
  principal     = "events.amazonaws.com"
  source_arn    = each.value.arn
}

# Emails when the guard itself fails or stops running, so its silence is never mistaken for low spend
resource "aws_cloudwatch_metric_alarm" "guard" {
  alarm_name          = "neon1-dev-guard-not-working"
  alarm_description   = "The dev spend guard had no clean run for 30 minutes."
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  evaluation_periods  = 2
  treat_missing_data  = "breaching"
  alarm_actions       = ["arn:aws:sns:us-east-1:${local.account}:1neon-prod-alerts"]

  metric_query {
    id          = "clean"
    expression  = "runs - errors"
    label       = "Clean runs"
    return_data = true
  }
  dynamic "metric_query" {
    for_each = { runs = "Invocations", errors = "Errors" }
    content {
      id = metric_query.key
      metric {
        namespace   = "AWS/Lambda"
        metric_name = metric_query.value
        period      = 900
        stat        = "Sum"
        dimensions  = { FunctionName = aws_lambda_function.guard.function_name }
      }
    }
  }
}


# --- A throwaway role and rule, so a stop can be tested without stopping dev ---


resource "aws_iam_role" "canary" {
  name = "neon1-dev-guard-canary"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { AWS = ["arn:aws:iam::${local.account}:user/${local.operator}", "${local.role_arn}${local.operator_role}"] } }]
  })
}

resource "aws_iam_role_policy" "canary" {
  name = "read-one-table"
  role = aws_iam_role.canary.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "dynamodb:DescribeTable", Resource = "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-credits-dev" }]
  })
}

resource "aws_cloudwatch_event_rule" "canary" {
  name                = "neon1-dev-guard-canary"
  description         = "Has no target. The guard's test pauses and resumes it."
  schedule_expression = "rate(1 day)"
}
