# account/ses-reputation.tf - Warns well before AWS would act on the account's mail. AWS wants bounces under
# 2% and can pause sending past 5%, which would stop sign-in codes too.

# The account's own bounce rate, as SES reports it (0.015 is 1.5%). Alarms go to the alert topic the uptime
# checks use; one standard alarm, about $0.10 a month beyond the free ten
resource "aws_cloudwatch_metric_alarm" "ses_bounce" {
  alarm_name          = "neon1-ses-bounce-rate"
  namespace           = "AWS/SES"
  metric_name         = "Reputation.BounceRate"
  statistic           = "Maximum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 0.015
  # SES reports only while mail is being sent
  treat_missing_data = "ignore"
  alarm_actions      = [aws_sns_topic.uptime.arn]
  ok_actions         = [aws_sns_topic.uptime.arn]
}
