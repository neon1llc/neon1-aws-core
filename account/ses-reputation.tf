# account/ses-reputation.tf - Warns well before AWS would act on the account's mail. AWS wants bounces under 5% and
# complaints under 0.1%, and can pause sending past 10% and 0.5%, which would stop sign-in codes too.

locals {
  # As SES reports them: 0.015 is 1.5%
  mail_rates = {
    bounce    = { metric = "Reputation.BounceRate", most = 0.015, about = "Over 1.5% of recent mail bounced. Look for a flood of codes or invitations to made-up addresses" }
    complaint = { metric = "Reputation.ComplaintRate", most = 0.0008, about = "More than 8 in 10,000 people marked recent mail as spam. See what was sent, and stop it" }
  }
}

# They go to the topic the uptime checks use, which emails each under its own name. About $0.10 a month each beyond the free ten
resource "aws_cloudwatch_metric_alarm" "mail_reputation" {
  for_each = local.mail_rates

  alarm_name          = "neon1-ses-${each.key}-rate"
  alarm_description   = "${each.value.about}. AWS can pause all sending, sign-in codes included."
  namespace           = "AWS/SES"
  metric_name         = each.value.metric
  statistic           = "Maximum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = each.value.most
  # SES reports only while mail is being sent
  treat_missing_data = "ignore"
  alarm_actions      = [aws_sns_topic.uptime.arn]
  ok_actions         = [aws_sns_topic.uptime.arn]
}
