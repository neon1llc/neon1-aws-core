# account/operator-signin.tf - Emails the owner a day before the operator sign-in lapses, and again if it has. The Mac
# sends the days left each hour with the jobs key (scripts/operator-signin.sh), so the reading doesn't depend on the
# sign-in. No reading means the Mac is asleep or off, which Tally's own alarm covers.

resource "aws_cloudwatch_metric_alarm" "operator_signin" {
  alarm_name          = "neon1-operator-signin-ending"
  alarm_description   = "The AWS operator sign-in on the Mac has a day or less left, or has lapsed. On the Mac, run scripts/operator-signin.sh login in neon1-aws-core"
  namespace           = "Tally"
  metric_name         = "OperatorSigninDaysLeft"
  statistic           = "Minimum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "LessThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = ["arn:aws:sns:us-east-1:${local.account}:neon1-admin-prod-alerts"]
}
