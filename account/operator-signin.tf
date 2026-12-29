# account/operator-signin.tf - Emails the owner when the operator sign-in on the Mac has a day or less left,
# and when the Mac has sent no count for three days. The Mac sends the days left each hour with the jobs key
# (scripts/operator-signin.sh), so the reading doesn't depend on the sign-in.

locals {
  signin_alerts = "arn:aws:sns:us-east-1:${local.account}:neon1-admin-prod-alerts"
}

# Stays on until the next sign-in, so it also covers one that has lapsed
resource "aws_cloudwatch_metric_alarm" "operator_signin" {
  alarm_name          = "neon1-operator-signin-ending"
  alarm_description   = "The AWS operator sign-in on the Mac has a day or less left, or has lapsed. On the Mac, run scripts/operator-signin.sh login in neon1-aws-core."
  namespace           = "Tally"
  metric_name         = "OperatorSigninDaysLeft"
  statistic           = "Minimum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "LessThanOrEqualToThreshold"
  threshold           = 1
  # A sleeping Mac sends nothing; the alarm keeps its state, so a wake doesn't email again
  treat_missing_data = "ignore"
  alarm_actions      = [local.signin_alerts]
}

moved {
  from = aws_cloudwatch_metric_alarm.operator_signin["ending"]
  to   = aws_cloudwatch_metric_alarm.operator_signin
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
