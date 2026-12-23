# dev-guard/main.tf - Stops dev when it costs too much. A function estimates today's spend from usage counts
# every five minutes, alerts the phone, and stops dev at the limit. AWS Budgets stops it too, from billing
# data that runs hours late. Production roles, rules, and data are never named here.


locals {
  account = var.expected_account_id
  notify  = "neon1-notify-prod"

  # Every dev role: apps, deployers, and the machine sign-in the test replayer uses. make dev-guard-check
  # fails when a role tagged Environment=dev is missing
  roles = [
    "1neon-dev-api", "1neon-dev-auth-trigger", "1neon-dev-machine-auth",
    "bright-dev-api",
    "neon1-admin-dev-lambda", "neon1-admin-dev-not-found", "neon1-admin-dev-signin-forward",
    "neon1-amplify-dev-api", "neon1-amplify-dev-lifecycle",
    "neon1-dev-auth", "neon1-dev-not-found",
    "neon1-notify-dev", "neon1-notify-dev-inbound",
    "github-1neon-dev-deploy", "github-neon1-site-dev-deploy",
  ]

  rules = [
    "1neon-dev-outbox", "bright-dev-digest", "bright-dev-retention",
    "neon1-admin-dev-daily", "neon1-admin-dev-leads",
    "neon1-amplify-dev-growth-daily", "neon1-amplify-dev-growth-send", "neon1-amplify-dev-raw-expiration",
  ]

  tables = ["1neon-dev", "bright-dev", "neon1-admin-dev-snapshots", "neon1-amplify-dev", "neon1-credits-dev", "neon1-notify-dev"]

  # Function memory in MB, for its compute cost
  functions = {
    "1neon-dev-api"    = 1024, "1neon-dev-auth-trigger" = 512, "1neon-dev-machine-auth" = 256
    "bright-dev-api"   = 512
    "neon1-admin-dev"  = 1024, "neon1-amplify-dev-api" = 256, "neon1-amplify-dev-lifecycle" = 128
    "neon1-notify-dev" = 256, "neon1-notify-dev-inbound" = 256
  }

  apis          = ["1neon-dev", "bright-dev-api", "neon1-amplify-dev", "neon1-admin-dev"]
  distributions = ["E3UUHHM5P1UB1A", "EJB358PQGN655"]

  # The admin user test scripts run as
  operator = "break-glass-admin"
  state    = "/neon1/dev-guard/state"

  role_arn = "arn:aws:iam::${local.account}:role/"
  rule_arn = "arn:aws:events:us-east-1:${local.account}:rule/"
}

data "aws_apigatewayv2_apis" "dev" {
  for_each = toset(local.apis)
  name     = each.key
}


# --- What a stop denies ---


# Dev roles lose everything until the stop is lifted
resource "aws_iam_policy" "app" {
  name        = "neon1-dev-spend-stop"
  description = "Dev passed its spend limit. Lift with make dev-lift in neon1-aws-core."
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Sid = "DevStopped", Effect = "Deny", Action = "*", Resource = "*" }]
  })
}

# The operator loses only dev's data and functions, and can still lift the stop
resource "aws_iam_policy" "operator" {
  name        = "neon1-dev-spend-stop-operator"
  description = "Dev passed its spend limit. Lift with make dev-lift in neon1-aws-core."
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


# Which warnings went out today, whether dev is stopped, and what a stop paused. The function writes it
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
  dynamic "source" {
    for_each = toset(["index.mjs", "estimate.mjs"])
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
    actions   = ["iam:ListAttachedRolePolicies"]
    resources = ["${local.role_arn}${local.roles[0]}", aws_iam_role.canary.arn]
  }
  statement {
    actions   = ["events:DescribeRule", "events:DisableRule", "events:EnableRule"]
    resources = [for r in concat(local.rules, [aws_cloudwatch_event_rule.canary.name]) : "${local.rule_arn}${r}"]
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
      CONFIG = jsonencode({
        tables        = local.tables
        functions     = local.functions
        apis          = [for a in local.apis : one(data.aws_apigatewayv2_apis.dev[a].ids)]
        distributions = local.distributions
        roles         = local.roles
        rules         = local.rules
        operator      = local.operator
        denyApp       = aws_iam_policy.app.arn
        denyOperator  = aws_iam_policy.operator.arn
        canary        = { role = aws_iam_role.canary.name, rule = aws_cloudwatch_event_rule.canary.name }
        state         = local.state
        notify        = local.notify
        warnings      = var.warnings_usd
        dayStop       = var.day_stop_usd
        monthStop     = var.month_stop_usd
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


# --- The monthly stop, from billing data ---


data "aws_iam_policy_document" "budgets_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["budgets.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "budget" {
  name               = "neon1-dev-guard-budget"
  assume_role_policy = data.aws_iam_policy_document.budgets_assume.json
}

resource "aws_iam_role_policy" "budget" {
  name = "neon1-dev-guard-budget"
  role = aws_iam_role.budget.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
      Resource  = [for r in concat(local.roles, [aws_iam_role.canary.name]) : "${local.role_arn}${r}"]
      Condition = { ArnEquals = { "iam:PolicyARN" = aws_iam_policy.app.arn } }
    }]
  })
}

# At 100% of the month's limit AWS denies the dev roles, and the guard then pauses the schedules. The canary
# action has already passed its 1% mark, so it proves that AWS really applies the policy
resource "aws_budgets_budget_action" "stop" {
  for_each = {
    dev    = { percent = 100, roles = local.roles }
    canary = { percent = 1, roles = [aws_iam_role.canary.name] }
  }
  budget_name       = "neon1-dev"
  action_type       = "APPLY_IAM_POLICY"
  approval_model    = "AUTOMATIC"
  notification_type = "ACTUAL"
  action_threshold {
    action_threshold_type  = "PERCENTAGE"
    action_threshold_value = each.value.percent
  }
  definition {
    iam_action_definition {
      policy_arn = aws_iam_policy.app.arn
      roles      = each.value.roles
    }
  }
  execution_role_arn = aws_iam_role.budget.arn
  subscriber {
    subscription_type = "SNS"
    address           = "arn:aws:sns:us-east-1:${local.account}:neon1-cost-alerts"
  }
  depends_on = [aws_iam_role_policy.budget]
}


# --- A throwaway role and rule, so a stop can be tested without stopping dev ---


resource "aws_iam_role" "canary" {
  name = "neon1-dev-guard-canary"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { AWS = "arn:aws:iam::${local.account}:user/${local.operator}" } }]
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
