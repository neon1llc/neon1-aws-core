# account/drift.tf - The daily check that AWS still matches each product's last production apply (drift/index.mjs), and its role.
#
# It runs here, in the stack applied only by hand, because it reads state files and function settings, which hold secrets. No
# role GitHub can use may start it, change it, or read what it reads (scripts/test_drift_guard.py).

locals {
  drift_name = "neon1-drift"
  # Each has its production state at <product>/prod, and its functions named <product>-prod or <product>-prod-*
  drift_products = ["1neon", "bright", "neon1-admin", "neon1-amplify", "neon1-chat", "neon1-notify", "neon1-verify"]
  drift_memory   = "drift/memory.json"
  # The name of every production bucket those stacks make
  drift_buckets = ["neon1-1neon-*-prod", "bright-prod-*", "neon1-admin-prod-*", "neon1-amplify-prod-*", "neon1-notify-inbound-prod-*"]
}


# Packaged from drift/, logs kept two weeks
data "archive_file" "drift" {
  type        = "zip"
  source_dir  = "${path.module}/drift"
  output_path = "${path.module}/.terraform/drift.zip"
  excludes    = ["index.test.mjs", "reader/.terraform"]
}

resource "aws_cloudwatch_log_group" "drift" {
  name              = "/aws/lambda/${local.drift_name}"
  retention_in_days = 14
}

# Only Lambda may assume its role
resource "aws_iam_role" "drift" {
  name = local.drift_name

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

# Admin's production sign-in pool. The one 1NEON and bright share is in records_keeper.tf
data "aws_cognito_user_pools" "admin_prod" {
  name = "neon1-admin-prod"
}

# Every action by name, so nothing AWS adds later comes with it. Settings only: no record, message, log, person, or stored
# parameter's value, and no stored object but the seven states
data "aws_iam_policy_document" "drift" {
  statement {
    sid       = "States"
    actions   = ["s3:GetObject"]
    resources = [for product in local.drift_products : "arn:aws:s3:::neon1-tfstate/${product}/prod/terraform.tfstate"]
  }

  statement {
    sid       = "Memory"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["arn:aws:s3:::neon1-tfstate/${local.drift_memory}"]
  }

  statement {
    sid       = "Log"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.drift.arn}:*"]
  }

  statement {
    sid       = "Email"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.security.arn]
  }

  # The topic is encrypted, and SNS asks for its key on the publisher's behalf
  statement {
    sid       = "EmailKey"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]
    resources = [aws_kms_key.cost_alerts.arn]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["sns.us-east-1.amazonaws.com"]
    }
  }

  statement {
    sid = "Functions"
    actions = [
      "lambda:GetFunction", "lambda:GetFunctionCodeSigningConfig", "lambda:GetFunctionConcurrency", "lambda:GetFunctionConfiguration",
      "lambda:GetFunctionEventInvokeConfig", "lambda:GetFunctionRecursionConfig", "lambda:GetPolicy", "lambda:GetRuntimeManagementConfig",
      "lambda:ListTags", "lambda:ListVersionsByFunction",
    ]
    resources = flatten([for product in local.drift_products : [
      "arn:aws:lambda:us-east-1:${local.account}:function:${product}-prod", "arn:aws:lambda:us-east-1:${local.account}:function:${product}-prod:*",
      "arn:aws:lambda:us-east-1:${local.account}:function:${product}-prod-*",
    ]])
  }

  # Its settings hold the header admin's API asks for. Admin's is the only distribution among these stacks
  statement {
    sid       = "AdminDistribution"
    actions   = ["cloudfront:GetDistribution"]
    resources = ["arn:aws:cloudfront::${local.account}:distribution/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = ["neon1-admin"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Environment"
      values   = ["prod"]
    }
  }

  statement {
    sid       = "Buckets"
    actions   = concat(["s3:ListBucket", "s3:ListTagsForResource"], [for part in ["AccelerateConfiguration", "Bucket*", "EncryptionConfiguration", "LifecycleConfiguration", "ReplicationConfiguration"] : "s3:Get${part}"])
    resources = [for name in local.drift_buckets : "arn:aws:s3:::${name}"]
  }

  # Listing shows whether an apply holds a state, and when it last changed
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::neon1-tfstate"]
  }

  # A client's settings would show its secret if it had one. None in these two pools does
  statement {
    sid = "SignIn"
    actions = [
      "cognito-idp:DescribeManagedLoginBranding", "cognito-idp:DescribeManagedLoginBrandingByClient", "cognito-idp:DescribeUserPool",
      "cognito-idp:DescribeUserPoolClient", "cognito-idp:GetGroup", "cognito-idp:GetUserPoolMfaConfig", "cognito-idp:ListTagsForResource",
      "cognito-idp:ListUserPoolClients",
    ]
    resources = concat(data.aws_cognito_user_pools.portal_prod.arns, data.aws_cognito_user_pools.admin_prod.arns)
  }

  # Names a table's default key and nothing more. Without it every table on that key looks changed
  statement {
    sid       = "KeyNames"
    actions   = ["kms:DescribeKey"]
    resources = ["arn:aws:kms:us-east-1:${local.account}:key/*"]
  }

  statement {
    sid       = "QueueLinks"
    actions   = ["lambda:ListTags"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:event-source-mapping:*"]
  }

  # An API's own settings, routes, and authorizers. API keys are kept under another path, which isn't here
  statement {
    sid       = "Apis"
    actions   = ["apigateway:GET"]
    resources = ["arn:aws:apigateway:us-east-1::/apis/*", "arn:aws:apigateway:us-east-1::/tags/*"]
  }

  # Settings with no stored secret in them. A subscription's do name its email address
  statement {
    sid = "Settings"
    actions = [
      "budgets:ListTagsForResource", "budgets:ViewBudget",
      "cloudfront:DescribeFunction", "cloudfront:GetFunction", "cloudfront:GetOriginAccessControl", "cloudfront:GetResponseHeadersPolicy", "cloudfront:ListTagsForResource",
      "cloudwatch:DescribeAlarms", "cloudwatch:ListTagsForResource",
      "cognito-idp:DescribeUserPoolDomain",
      "dynamodb:DescribeContinuousBackups", "dynamodb:DescribeTable", "dynamodb:DescribeTimeToLive", "dynamodb:ListTagsOfResource",
      "events:DescribeRule", "events:ListTagsForResource", "events:ListTargetsByRule",
      "guardduty:GetMalwareProtectionPlan", "guardduty:ListTagsForResource",
      "iam:GetPolicy", "iam:GetPolicyVersion", "iam:GetRole", "iam:GetRolePolicy", "iam:ListAttachedRolePolicies", "iam:ListPolicyVersions", "iam:ListRolePolicies",
      "lambda:GetEventSourceMapping",
      "logs:DescribeLogGroups", "logs:DescribeMetricFilters", "logs:ListTagsForResource",
      "route53:GetHostedZone", "route53:ListResourceRecordSets",
      "ses:DescribeActiveReceiptRuleSet", "ses:DescribeReceiptRule", "ses:DescribeReceiptRuleSet", "ses:GetConfigurationSet", "ses:GetEmailIdentity",
      "ses:GetEmailIdentityPolicies", "ses:ListTagsForResource",
      "sms-voice:DescribeOptOutLists", "sms-voice:DescribePhoneNumbers", "sms-voice:ListTagsForResource",
      "sns:GetSubscriptionAttributes", "sns:GetTopicAttributes", "sns:ListTagsForResource",
      "sqs:GetQueueAttributes", "sqs:GetQueueUrl", "sqs:ListQueueTags",
      # A stored parameter's name, version, and type. Its value takes ssm:GetParameter, which isn't here
      "ssm:DescribeParameters",
      "states:DescribeStateMachine", "states:ListStateMachineVersions", "states:ListTagsForResource",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "drift" {
  name   = local.drift_name
  role   = aws_iam_role.drift.id
  policy = data.aws_iam_policy_document.drift.json
}

# Room for Terraform and its AWS provider, which it downloads to /tmp and checks against the checksums in drift/
resource "aws_lambda_function" "drift" {
  function_name    = "neon1-drift"
  role             = aws_iam_role.drift.arn
  runtime          = "nodejs24.x"
  handler          = "index.handler"
  filename         = data.archive_file.drift.output_path
  source_code_hash = data.archive_file.drift.output_base64sha256
  timeout          = 900
  memory_size      = 3008

  ephemeral_storage {
    size = 3072
  }

  environment {
    variables = {
      ACCOUNT_ID   = local.account
      MEMORY_KEY   = local.drift_memory
      PRODUCTS     = join(",", local.drift_products)
      STATE_BUCKET = "neon1-tfstate"
      TOPIC_ARN    = aws_sns_topic.security.arn
    }
  }

  depends_on = [aws_cloudwatch_log_group.drift]
}

# A run that failed isn't tried again by itself, or its email could go twice. The alarm below says so instead
resource "aws_lambda_function_event_invoke_config" "drift" {
  function_name          = aws_lambda_function.drift.function_name
  maximum_retry_attempts = 0
}

# 5:41 AM Eastern in winter, before the day's work
resource "aws_cloudwatch_event_rule" "drift" {
  name                = local.drift_name
  description         = "The daily check that AWS matches each product's last production apply"
  schedule_expression = "cron(41 10 * * ? *)"
}

resource "aws_cloudwatch_event_target" "drift" {
  rule = aws_cloudwatch_event_rule.drift.name
  arn  = aws_lambda_function.drift.arn
}

resource "aws_lambda_permission" "drift" {
  statement_id  = "AllowSchedule"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.drift.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.drift.arn
}

# A check that stopped looks the same as one with nothing to say. 30 hours without a run that finished means a day was missed
resource "aws_cloudwatch_metric_alarm" "drift_missing" {
  alarm_name          = "neon1-drift-missing"
  alarm_description   = "The daily check that AWS matches its code hasn't finished for 30 hours. Its log is /aws/lambda/${local.drift_name}."
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  evaluation_periods  = 30
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.uptime.arn]
  ok_actions          = [aws_sns_topic.uptime.arn]

  metric_query {
    id          = "finished"
    expression  = "started - failed"
    label       = "Runs that finished"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = { started = "Invocations", failed = "Errors" }
    content {
      id = metric_query.key
      metric {
        namespace   = "AWS/Lambda"
        metric_name = metric_query.value
        dimensions  = { FunctionName = aws_lambda_function.drift.function_name }
        period      = 3600
        stat        = "Sum"
      }
    }
  }
}
