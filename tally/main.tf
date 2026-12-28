# tally/main.tf - Emails the owner when Tally, the record of timed work on the Mac, stops for half a day. The Mac sends a
# reading while Tally is healthy, so no reading means Tally stopped or the Mac is off. Twelve hours covers a normal night asleep.

resource "aws_cloudwatch_metric_alarm" "tally_stopped" {
  alarm_name          = "neon1-tally-stopped"
  alarm_description   = "Tally has not reported for 12 hours: it stopped, or the Mac has been asleep or off."
  namespace           = "Tally"
  metric_name         = "Refreshed"
  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 12
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = ["arn:aws:sns:us-east-1:${var.expected_account_id}:neon1-admin-prod-alerts"]
  ok_actions          = ["arn:aws:sns:us-east-1:${var.expected_account_id}:neon1-admin-prod-alerts"]
}
