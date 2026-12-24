# dev-guard/budgets.tf - The spending meter: one budget for each kind of work that can run up a cost. A job asks for
# room before it runs; at a budget's limit only that kind of work stops. Dev, production, and paid AI credit never do.


locals {
  meter = "neon1-dev-budgets"

  # Micro-dollars, as the meter counts
  budgets = {
    for id, b in var.budgets : id => merge(b, { limit = { for month, usd in b.limit : month => floor(usd * 1000000 + 0.5) } })
  }
  meter_functions = {
    # What scripts and deploys call. It can hold and count spending, and nothing more
    job = "Holds and counts what a job spends"
    # What neon1-admin calls for the owner: every budget, and additions
    owner = "Shows every budget and adds to one"
  }
}

# One row a month, and a log line for each job, stop, and addition
resource "aws_dynamodb_table" "budgets" {
  name                        = local.meter
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "pk"
  range_key                   = "sk"
  deletion_protection_enabled = true

  attribute {
    name = "pk"
    type = "S"
  }
  attribute {
    name = "sk"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

data "archive_file" "budgets" {
  type        = "zip"
  output_path = "${path.module}/.terraform/budgets.zip"
  dynamic "source" {
    for_each = toset(["budgets.mjs", "meter.mjs", "meter-aws.mjs"])
    content {
      filename = source.value
      content  = file("${path.module}/lambda/${source.value}")
    }
  }
}

resource "aws_cloudwatch_log_group" "budgets" {
  for_each          = local.meter_functions
  name              = "/aws/lambda/${local.meter}-${each.key}"
  retention_in_days = 14
}

resource "aws_iam_role" "budgets" {
  for_each           = local.meter_functions
  name               = "${local.meter}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "budgets" {
  for_each = local.meter_functions

  statement {
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:Query"]
    resources = [aws_dynamodb_table.budgets.arn]
  }
  # Free AI use is counted in the credit ledger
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
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:${local.notify}"]
  }
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.budgets[each.key].arn}:*"]
  }

  # The free pool's addition goes in the ledger's own pool rows, never an account's; the bill is read once a week
  dynamic "statement" {
    for_each = each.key == "owner" ? [1] : []
    content {
      actions   = ["dynamodb:PutItem"]
      resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-credits-dev"]
      condition {
        test     = "ForAllValues:StringEquals"
        variable = "dynamodb:LeadingKeys"
        values   = ["CPOOL"]
      }
    }
  }
  dynamic "statement" {
    for_each = each.key == "owner" ? [1] : []
    content {
      actions   = ["ce:GetCostAndUsage"]
      resources = ["*"]
    }
  }
}

resource "aws_iam_role_policy" "budgets" {
  for_each = local.meter_functions
  name     = "meter"
  role     = aws_iam_role.budgets[each.key].id
  policy   = data.aws_iam_policy_document.budgets[each.key].json
}

resource "aws_lambda_function" "budgets" {
  for_each         = local.meter_functions
  function_name    = "${local.meter}-${each.key}"
  description      = each.value
  role             = aws_iam_role.budgets[each.key].arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = "meter-aws.${each.key}"
  filename         = data.archive_file.budgets.output_path
  source_code_hash = data.archive_file.budgets.output_base64sha256
  memory_size      = 256
  timeout          = 30

  environment {
    variables = {
      METER_TABLE   = aws_dynamodb_table.budgets.name
      CREDITS_TABLE = "neon1-credits-dev"
      NOTIFY        = local.notify
      ADMIN_LINK    = "https://admin-dev.neon1.tech/#financials"
      BUDGETS = jsonencode({
        budgets  = local.budgets
        ceiling  = floor(var.additions_ceiling_usd * 1000000 + 0.5)
        devLimit = { for month, usd in var.month_alert_usd : month => floor(usd * 1000000 + 0.5) }
      })
    }
  }

  depends_on = [aws_cloudwatch_log_group.budgets, aws_iam_role_policy.budgets]
}

# Mondays: the meter's count against AWS's bill, one Cost Explorer request
resource "aws_cloudwatch_event_rule" "reconcile" {
  name                = "${local.meter}-reconcile"
  schedule_expression = "cron(0 13 ? * MON *)"
}

resource "aws_cloudwatch_event_target" "reconcile" {
  rule  = aws_cloudwatch_event_rule.reconcile.name
  arn   = aws_lambda_function.budgets["owner"].arn
  input = jsonencode({ do = "reconcile" })
}

resource "aws_lambda_permission" "reconcile" {
  statement_id  = "AllowReconcile"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.budgets["owner"].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.reconcile.arn
}
