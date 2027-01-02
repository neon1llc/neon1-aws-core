# account/traffic_alerts.tf - A warning long before CloudFront starts to bill. The first 1,024 GB a month sent to visitors are free across the
# whole account, every site together, and bright's recorded voice is sent from them. The alert goes where every budget's does.


resource "aws_budgets_budget" "cloudfront_traffic" {
  depends_on = [aws_sns_topic_policy.cost_alerts]

  name         = "neon1-cloudfront-traffic"
  budget_type  = "USAGE"
  limit_amount = "1024.0"
  limit_unit   = "GB"
  time_unit    = "MONTHLY"

  # Bytes sent to visitors, by the edge region that sent them, as the bill names them
  cost_filter {
    name = "UsageType"
    values = [for region in ["US", "CA", "EU", "JP", "AP", "AU", "IN", "SA", "ME", "ZA"] : "${region}-DataTransfer-Out-Bytes"]
  }

  # A quarter gone, half gone, and a month that is heading past the free amount
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 25
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
    subscriber_sns_topic_arns  = [local.cost_topic_arn]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 50
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
    subscriber_sns_topic_arns  = [local.cost_topic_arn]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = var.alert_emails
    subscriber_sns_topic_arns  = [local.cost_topic_arn]
  }
}
