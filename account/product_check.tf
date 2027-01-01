# account/product_check.tf - Every five minutes one small function asks each product whether it answers
# (product-check/index.mjs). One alarm covers them all, and the
# function's log names the product. A second says when the check itself stopped.


# Packaged from product-check/index.mjs, logs kept two weeks
data "archive_file" "product_check" {
  type        = "zip"
  source_file = "${path.module}/product-check/index.mjs"
  output_path = "${path.module}/.terraform/product-check.zip"
}

resource "aws_cloudwatch_log_group" "product_check" {
  name              = "/aws/lambda/neon1-product-check"
  retention_in_days = 14
}

# Only Lambda may assume its role
resource "aws_iam_role" "product_check" {
  name = "neon1-product-check"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

# It asks public addresses, so all it needs is its own log
resource "aws_iam_role_policy" "product_check" {
  name = "neon1-product-check"
  role = aws_iam_role.product_check.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.product_check.arn}:*" },
    ]
  })
}

# Room for two rounds of six-second requests and the wait between them
resource "aws_lambda_function" "product_check" {
  function_name    = "neon1-product-check"
  role             = aws_iam_role.product_check.arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  memory_size      = 128
  handler          = "index.handler"
  filename         = data.archive_file.product_check.output_path
  source_code_hash = data.archive_file.product_check.output_base64sha256
  timeout          = 60

  depends_on = [aws_cloudwatch_log_group.product_check, aws_iam_role_policy.product_check]
}

# A failed run is counted once: the next one is five minutes away
resource "aws_lambda_function_event_invoke_config" "product_check" {
  function_name          = aws_lambda_function.product_check.function_name
  maximum_retry_attempts = 0
}

resource "aws_cloudwatch_event_rule" "product_check" {
  name                = "neon1-product-check"
  description         = "Asks each product whether it answers"
  schedule_expression = "rate(5 minutes)"
}

resource "aws_cloudwatch_event_target" "product_check" {
  rule = aws_cloudwatch_event_rule.product_check.name
  arn  = aws_lambda_function.product_check.arn
}

# Only that rule may invoke it
resource "aws_lambda_permission" "product_check" {
  statement_id  = "AllowSchedule"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.product_check.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.product_check.arn
}

# Two failed runs of the last three, so one bad minute sends nothing
resource "aws_cloudwatch_metric_alarm" "product_check" {
  alarm_name          = "neon1-product-check"
  alarm_description   = "A product failed its outside check. The log /aws/lambda/neon1-product-check names the product and what it answered."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = aws_lambda_function.product_check.function_name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.uptime.arn]
  ok_actions          = [aws_sns_topic.uptime.arn]
}

# A check that stopped looks the same as one with nothing to say, so half an hour without a run emails too
resource "aws_cloudwatch_metric_alarm" "product_check_missing" {
  alarm_name          = "neon1-product-check-missing"
  alarm_description   = "The check that asks each product whether it answers hasn't run for half an hour. Its log is /aws/lambda/neon1-product-check."
  namespace           = "AWS/Lambda"
  metric_name         = "Invocations"
  dimensions          = { FunctionName = aws_lambda_function.product_check.function_name }
  statistic           = "Sum"
  period              = 600
  evaluation_periods  = 3
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.uptime.arn]
  ok_actions          = [aws_sns_topic.uptime.arn]
}
