# edge-dev/budgets.tf - Alerts on dev's spend.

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
    name   = "TagKeyValue"
    values = ["user:Environment$dev"]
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
    name   = "TagKeyValue"
    values = ["user:Environment$dev"]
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
