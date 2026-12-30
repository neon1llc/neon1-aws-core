# account/uptime.tf - Outside checks of neon1.tech and the 1NEON API, so an uptime figure rests on data and
# not on my guess. Route 53 asks each from several places every 30 seconds, and an alarm emails when one
# fails three checks in a row.


# The home page is served from CloudFront, so a 2xx or 3xx answer means the whole path works
resource "aws_route53_health_check" "site" {
  fqdn              = "neon1.tech"
  port              = 443
  type              = "HTTPS"
  resource_path     = "/"
  request_interval  = 30
  failure_threshold = 3

  tags = {
    Name = "neon1-site"
  }
}


# The portal's API, asked separately: the home page stays up when the API is down
resource "aws_route53_health_check" "api" {
  fqdn              = "neon1.tech"
  port              = 443
  type              = "HTTPS"
  resource_path     = "/1NEON/api/health"
  request_interval  = 30
  failure_threshold = 3

  tags = {
    Name = "neon1-1neon-api"
  }
}


# The key the alert topic used before it moved to the shared one in cost-alerts.tf. Nothing is encrypted under it once the
# topic has moved; delete it only with Pradeep's yes
resource "aws_kms_key" "uptime" {
  description             = "neon1 uptime alert topic"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdministers"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${local.account}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AlarmsPublish"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceAccount" = local.account } }
      },
    ]
  })
}

resource "aws_kms_alias" "uptime" {
  name          = "alias/neon1-uptime"
  target_key_id = aws_kms_key.uptime.key_id
}


# The alarm publishes here, and the function below turns each change into a short email
resource "aws_sns_topic" "uptime" {
  name              = "neon1-uptime"
  kms_master_key_id = aws_kms_key.cost_alerts.arn
}

# Who may publish: this account's alarms and services, as the policy AWS gives a new topic allows, and the hourly check
# below. A topic policy replaces that default, so its statement is kept word for word
resource "aws_sns_topic_policy" "uptime" {
  arn = aws_sns_topic.uptime.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "__default_statement_ID"
        Effect    = "Allow"
        Principal = { AWS = "*" }
        Action = [
          "SNS:GetTopicAttributes", "SNS:SetTopicAttributes", "SNS:AddPermission", "SNS:RemovePermission",
          "SNS:DeleteTopic", "SNS:Subscribe", "SNS:ListSubscriptionsByTopic", "SNS:Publish",
        ]
        Resource  = aws_sns_topic.uptime.arn
        Condition = { StringEquals = { "AWS:SourceOwner" = local.account } }
      },
      {
        Sid       = "HourlyCheckPublishes"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.uptime.arn
        Condition = { ArnEquals = { "aws:SourceArn" = aws_cloudwatch_event_rule.alert_path_check.arn } }
      },
    ]
  })
}

# Every hour a marked message takes the road every alarm takes: this topic, the function below, and neon1-notify, which
# checks its own parts and tells the outside watcher. If any of them stops, the watcher stops hearing and says so. Before
# this, neon1-notify's schedule called neon1-notify itself, which proved nothing about the topic or the function between
resource "aws_cloudwatch_event_rule" "alert_path_check" {
  name                = "neon1-alert-path-check"
  description         = "Sends an hourly check down the path every alarm takes"
  schedule_expression = "rate(1 hour)"
}

resource "aws_cloudwatch_event_target" "alert_path_check" {
  rule  = aws_cloudwatch_event_rule.alert_path_check.name
  arn   = aws_sns_topic.uptime.arn
  input = jsonencode({ checkIn = true })
}

# Each alarm change goes to the function below
resource "aws_sns_topic_subscription" "uptime_alert" {
  topic_arn = aws_sns_topic.uptime.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.uptime_alert.arn
}


# --- The plain-language email, sent through neon1-notify ---


# Packaged from uptime-alert/index.mjs, logs kept two weeks
data "archive_file" "uptime_alert" {
  type        = "zip"
  source_file = "${path.module}/uptime-alert/index.mjs"
  output_path = "${path.module}/.terraform/uptime-alert.zip"
}

resource "aws_cloudwatch_log_group" "uptime_alert" {
  name              = "/aws/lambda/neon1-uptime-alert"
  retention_in_days = 14
}

# Only Lambda may assume its role
resource "aws_iam_role" "uptime_alert" {
  name = "neon1-uptime-alert"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

# Only what it does: write its log, read the alarm's history, and ask neon1-notify to send
resource "aws_iam_role_policy" "uptime_alert" {
  name = "neon1-uptime-alert"
  role = aws_iam_role.uptime_alert.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.uptime_alert.arn}:*" },
      { Effect = "Allow", Action = "cloudwatch:DescribeAlarmHistory", Resource = [for name in ["neon1-site-down", "neon1-api-down"] : "arn:aws:cloudwatch:us-east-1:${local.account}:alarm:${name}"] },
      { Effect = "Allow", Action = "lambda:InvokeFunction", Resource = "arn:aws:lambda:us-east-1:${local.account}:function:neon1-notify-prod" },
      { Effect = "Allow", Action = "sqs:SendMessage", Resource = aws_sqs_queue.alerts_unsent.arn },
    ]
  })
}

# Sends through the prod notify function to the alert addresses
resource "aws_lambda_function" "uptime_alert" {
  function_name    = "neon1-uptime-alert"
  role             = aws_iam_role.uptime_alert.arn
  runtime          = "nodejs24.x"
  handler          = "index.handler"
  filename         = data.archive_file.uptime_alert.output_path
  source_code_hash = data.archive_file.uptime_alert.output_base64sha256
  timeout          = 30

  environment {
    variables = {
      NOTIFY_FUNCTION = "neon1-notify-prod"
      RECIPIENTS      = join(",", var.alert_emails)
    }
  }

  # An alert it couldn't pass on after Lambda's two more tries is kept, not dropped (neon1-alerts-unsent, uptime.tf)
  dead_letter_config {
    target_arn = aws_sqs_queue.alerts_unsent.arn
  }

  depends_on = [aws_cloudwatch_log_group.uptime_alert, aws_iam_role_policy.uptime_alert]
}

# Only the uptime topic may invoke it
resource "aws_lambda_permission" "uptime_alert" {
  statement_id  = "AllowUptimeTopic"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.uptime_alert.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.uptime.arn
}


# Route 53 publishes a 1 while the site is healthy and a 0 when it isn't. A missing reading counts as down,
# so a broken check can't read as an outage-free month
resource "aws_cloudwatch_metric_alarm" "site_down" {
  alarm_name          = "neon1-site-down"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  dimensions          = { HealthCheckId = aws_route53_health_check.site.id }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 2
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.uptime.arn]
  ok_actions          = [aws_sns_topic.uptime.arn]
}


# The same rule for the API
resource "aws_cloudwatch_metric_alarm" "api_down" {
  alarm_name          = "neon1-api-down"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  dimensions          = { HealthCheckId = aws_route53_health_check.api.id }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 2
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.uptime.arn]
  ok_actions          = [aws_sns_topic.uptime.arn]
}


# --- Refused calls ---


# One alarm for every function in the account, dev's included, in place of one for each API ($0.10 a month each). Lambda
# refuses a call when a function or the account is out of room; the Throttles metric in the console says which
resource "aws_cloudwatch_metric_alarm" "throttles" {
  alarm_name          = "neon1-functions-throttled"
  alarm_description   = "Lambda refused five or more calls in five minutes, in any function. Open Throttles by function name in CloudWatch to see which. Expected while Neo is paused with concurrency = 0."
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 5
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.uptime.arn]
  ok_actions          = [aws_sns_topic.uptime.arn]
}

# The uptime and cost functions hand each alert to neon1-notify. When that fails three times running, the alert itself
# used to be gone, and only the "an alert may not have been sent" email said so. Here it is kept for 14 days, encrypted,
# with the alarm's own words in it. To read what waits:
#   aws sqs receive-message --queue-url "$(aws sqs get-queue-url --queue-name neon1-alerts-unsent --query QueueUrl --output text)" --max-number-of-messages 10
# No alarm of its own: each function's failure alarm already emails directly, and a queue costs nothing while empty
resource "aws_sqs_queue" "alerts_unsent" {
  name                      = "neon1-alerts-unsent"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
}
