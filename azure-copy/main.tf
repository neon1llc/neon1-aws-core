# azure-copy/main.tf - The AWS side: the job, its role, its schedules, and an alarm when a copy is missed.

locals {
  name    = "neon1-azure-copy-${var.env}"
  table   = "arn:aws:dynamodb:us-east-1:${var.expected_account_id}:table/1neon-${var.env}"
  buckets = ["neon1-1neon-docs-${var.env}", "neon1-1neon-records-${var.env}"]
  groups  = [for name in var.log_groups : "arn:aws:logs:us-east-1:${var.expected_account_id}:log-group:${name}:*"]
  alerts  = "arn:aws:sns:us-east-1:${var.expected_account_id}:neon1-admin-prod-alerts"
}


# Where the table export lands before it is sealed; emptied after a day
resource "aws_s3_bucket" "staging" {
  bucket        = "${local.name}-${var.expected_account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "staging" {
  bucket                  = aws_s3_bucket.staging.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "staging" {
  bucket = aws_s3_bucket.staging.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "TlsOnly"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.staging.arn, "${aws_s3_bucket.staging.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

resource "aws_s3_bucket_lifecycle_configuration" "staging" {
  bucket = aws_s3_bucket.staging.id

  rule {
    id     = "empty"
    status = "Enabled"
    filter {}

    expiration {
      days = 1
    }
  }
}


resource "aws_iam_role" "job" {
  name = local.name

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "job" {
  name = "copy"
  role = aws_iam_role.job.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "TokenForAzureOnly"
        Effect   = "Allow"
        Action   = "sts:GetWebIdentityToken"
        Resource = "*"
        Condition = {
          "ForAllValues:StringEquals" = { "sts:IdentityTokenAudience" = "api://AzureADTokenExchange" }
          NumericLessThanEquals       = { "sts:DurationSeconds" = 300 }
        }
      },
      {
        Sid      = "ExportTheTable"
        Effect   = "Allow"
        Action   = ["dynamodb:ExportTableToPointInTime", "dynamodb:DescribeTable"]
        Resource = local.table
      },
      { Sid = "WatchTheExport", Effect = "Allow", Action = "dynamodb:DescribeExport", Resource = "${local.table}/export/*" },
      {
        Sid      = "Staging"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject", "s3:AbortMultipartUpload", "s3:ListBucket"]
        Resource = [aws_s3_bucket.staging.arn, "${aws_s3_bucket.staging.arn}/*"]
      },
      {
        Sid      = "ReadTheFiles"
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetObject", "s3:GetObjectTagging"]
        Resource = flatten([for b in local.buckets : ["arn:aws:s3:::${b}", "arn:aws:s3:::${b}/*"]])
      },
      { Sid = "ReadChosenLogs", Effect = "Allow", Action = "logs:FilterLogEvents", Resource = local.groups },
      {
        Sid       = "ReportSuccess"
        Effect    = "Allow"
        Action    = "cloudwatch:PutMetricData"
        Resource  = "*"
        Condition = { StringEquals = { "cloudwatch:namespace" = "AzureCopy" } }
      },
      { Sid = "OwnLogs", Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.job.arn}:*" },
    ]
  })
}


resource "aws_cloudwatch_log_group" "job" {
  name              = "/aws/lambda/${local.name}"
  retention_in_days = 14
}

# Run `npm ci --omit=dev` in job/ first
data "archive_file" "job" {
  type        = "zip"
  source_dir  = "${path.module}/job"
  output_path = "${path.module}/job.zip"
  excludes    = ["lib.test.mjs"]
}

resource "aws_lambda_function" "job" {
  function_name    = local.name
  role             = aws_iam_role.job.arn
  runtime          = "nodejs24.x"
  architectures    = ["arm64"]
  handler          = "index.handler"
  filename         = data.archive_file.job.output_path
  source_code_hash = data.archive_file.job.output_base64sha256
  timeout          = 900
  memory_size      = 3008

  environment {
    variables = {
      ENVIRONMENT     = var.env
      TABLE_ARN       = local.table
      STAGING_BUCKET  = aws_s3_bucket.staging.id
      FILE_BUCKETS    = join(",", local.buckets)
      LOG_GROUPS      = join(",", var.log_groups)
      AGE_RECIPIENT   = var.age_recipient
      AZURE_TENANT_ID = data.azurerm_client_config.current.tenant_id
      AZURE_CLIENT_ID = azurerm_user_assigned_identity.job.client_id
      AZURE_ACCOUNT   = azurerm_storage_account.copy.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.job]
}


# A failed run is not repeated: a repeat would leave a second locked part-copy. The alarm reports a missed copy
resource "aws_lambda_function_event_invoke_config" "job" {
  function_name          = aws_lambda_function.job.function_name
  maximum_retry_attempts = 0
}


# Logs run every six days: each run reads fourteen, and an alarm can look back seven at most
resource "aws_iam_role" "schedule" {
  name = "${local.name}-schedule"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "scheduler.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "schedule" {
  name = "run"
  role = aws_iam_role.schedule.id

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "lambda:InvokeFunction", Resource = aws_lambda_function.job.arn }]
  })
}

resource "aws_scheduler_schedule" "job" {
  for_each            = { data = var.data_schedule, logs = "rate(6 days)" }
  name                = "${local.name}-${each.key}"
  schedule_expression = each.value

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.job.arn
    role_arn = aws_iam_role.schedule.arn
    input    = jsonencode({ kind = each.key })

    retry_policy {
      maximum_retry_attempts = 2
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "missed" {
  for_each            = { data = var.data_alarm_days, logs = 7 }
  alarm_name          = "${local.name}-${each.key}-missed"
  alarm_description   = "No successful ${each.key} copy to Azure in ${each.value} days (${var.env})."
  evaluation_periods  = each.value
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = [local.alerts]

  # A day with no success counts as zero, so an older success can't stand in for it
  metric_query {
    id          = "filled"
    expression  = "FILL(copies, 0)"
    return_data = true
  }

  metric_query {
    id = "copies"
    metric {
      namespace   = "AzureCopy"
      metric_name = "Succeeded"
      dimensions  = { Kind = each.key, Env = var.env }
      stat        = "Sum"
      period      = 86400
    }
  }
}
