# edge-dev/budgets.tf - What development costs, by the month and by the day. Both count the "development" value of the
# neon1-run-rate cost category (account/main.tf), so the $15 budget and these never count the same dollar, or miss one.


# The account's cost-alert topic, which also receives this budget's alerts
locals {
  cost_alert_topic = "arn:aws:sns:us-east-1:${data.aws_caller_identity.current.account_id}:neon1-cost-alerts"
}


# December 2026 is $60 and January 2027 is $30; later months are $5.
# AWS takes twelve planned months at a time: extend by November 2027. Amounts are written as AWS returns them ("5.0"), or
# every plan shows all twelve months removed and added back
locals {
  dev_month_usd = merge(
    { "2026-12" = "60.0", "2027-01" = "30.0" },
    { for m in range(2, 12) : format("2027-%02d", m) => "5.0" },
  )
}


# The month, against the amounts planned above
resource "aws_budgets_budget" "dev" {
  name        = "neon1-dev"
  budget_type = "COST"
  time_unit   = "MONTHLY"

  dynamic "planned_limit" {
    for_each = local.dev_month_usd
    content {
      start_time = "${planned_limit.key}-01_00:00"
      amount     = planned_limit.value
      unit       = "USD"
    }
  }

  cost_filter {
    name   = "CostCategory"
    values = ["neon1-run-rate$development"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
    subscriber_sns_topic_arns  = [local.cost_alert_topic]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
    subscriber_sns_topic_arns  = [local.cost_alert_topic]
  }
}


# A day's dev spend, so a runaway test loop shows the next day instead of in the monthly total. Heavy
# deploy days run about $1.20. AWS updates billing a few times a day, so this can trail by up to a day
resource "aws_budgets_budget" "dev_daily" {
  name         = "neon1-dev-daily"
  budget_type  = "COST"
  limit_amount = "1.5"
  limit_unit   = "USD"
  time_unit    = "DAILY"

  cost_filter {
    name   = "CostCategory"
    values = ["neon1-run-rate$development"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
    subscriber_sns_topic_arns  = [local.cost_alert_topic]
  }
}
