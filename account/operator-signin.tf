# account/operator-signin.tf - Emails the owner when the operator sign-in on the Mac has a day left, when it has
# lapsed, and when the Mac has sent no count for three days. The Mac sends the days left each hour with the jobs key
# (scripts/operator-signin.sh), so the reading doesn't depend on the sign-in.

locals {
  signin_alerts = "arn:aws:sns:us-east-1:${local.account}:neon1-admin-prod-alerts"
  signin_alarms = {
    ending = { threshold = 1, says = "The AWS operator sign-in on the Mac has a day or less left." }
    lapsed = { threshold = 0, says = "The AWS operator sign-in on the Mac has lapsed." }
  }
}

resource "aws_cloudwatch_metric_alarm" "operator_signin" {
  for_each = local.signin_alarms

  alarm_name          = "neon1-operator-signin-${each.key}"
  alarm_description   = "${each.value.says} On the Mac, run scripts/operator-signin.sh login in neon1-aws-core."
  namespace           = "Tally"
  metric_name         = "OperatorSigninDaysLeft"
  statistic           = "Minimum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "LessThanOrEqualToThreshold"
  threshold           = each.value.threshold
  # A sleeping Mac sends nothing; the alarm keeps its state, so a wake doesn't email again
  treat_missing_data = "ignore"
  alarm_actions      = [local.signin_alerts]
}

# A count that stops arriving would otherwise look the same as a healthy sign-in
resource "aws_cloudwatch_metric_alarm" "operator_signin_silent" {
  alarm_name          = "neon1-operator-signin-silent"
  alarm_description   = "The Mac has sent no operator sign-in count for three days: it is off, or the hourly job or its key is broken."
  namespace           = "Tally"
  metric_name         = "OperatorSigninDaysLeft"
  statistic           = "SampleCount"
  period              = 86400
  evaluation_periods  = 3
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = [local.signin_alerts]
}
