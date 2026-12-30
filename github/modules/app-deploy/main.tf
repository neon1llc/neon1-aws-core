# github/modules/app-deploy/main.tf - One app's deploy role in one environment: it plans the app's stack and ships its code.
#
# Every role ships function code, routes, and web files. A stack whose function roles carry a permission ceiling also gets
# new functions, their permissions under that ceiling, and log settings, and in production also schedules and alarms: an event
# rule can listen to the whole account and an alarm can call any topic, so no dev role may write one. No role deletes
# anything but its own state lock, and none can change what holds or guards data: tables, buckets and their rules, sign-in,
# API authorizers, DNS, mail, CloudFront, trust policies, parameters, and budgets. A plan with any of those stops in the
# app's own check (scripts/apply-stack.mjs) and is applied by hand.


locals {
  regional = "us-east-1:${var.account}"

  # The stack's own names: the prefix alone, and the prefix with a dash. "neon1-notify-dev*" would also match a "neon1-notify-devices"
  names = [var.prefix, "${var.prefix}-*"]
  api   = var.api_name == "" ? "" : one(data.aws_apigatewayv2_apis.app[0].ids)

  functions = [for n in local.names : "arn:aws:lambda:${local.regional}:function:${n}"]
  roles     = [for n in local.names : "arn:aws:iam::${var.account}:role/${n}"]
  log_groups = flatten([for n in local.names : [
    "arn:aws:logs:${local.regional}:log-group:/aws/lambda/${n}",
    "arn:aws:logs:${local.regional}:log-group:/aws/apigateway/${n}",
  ]])
  alarms   = [for n in local.names : "arn:aws:cloudwatch:${local.regional}:alarm:${n}"]
  rules    = [for n in local.names : "arn:aws:events:*:${var.account}:rule/${n}"]
  workflow = replace(var.subject, "/^repo:([^@]+)@[0-9]+/([^@]+)@[0-9]+:ref:(.*)$/", "$1/$2/.github/workflows/deploy.yml@$3")
  queues   = [for n in local.names : "arn:aws:sqs:${local.regional}:${n}"]
  machines = [for n in local.names : "arn:aws:states:${local.regional}:stateMachine:${n}"]
  bounded  = var.boundary_arn != ""
  prod     = endswith(var.name, "-prod")
}


# An API's ID is random, so its name finds it. A replaced API needs this stack applied again
data "aws_apigatewayv2_apis" "app" {
  count = var.api_name == "" ? 0 : 1
  name  = var.api_name
}


data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [var.subject]
    }

    # Only the deploy workflow, as it is on that branch
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:job_workflow_ref"
      values   = [local.workflow]
    }
  }
}


resource "aws_iam_role" "deploy" {
  name                 = "github-${var.name}-deploy"
  description          = "GitHub Actions deploys of ${var.name}"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600
}


# --- What a deploy changes ---

data "aws_iam_policy_document" "ship" {
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${var.state_bucket}"]
  }

  # Its own state, which it can't delete, and the lock beside it, which it can
  statement {
    sid       = "State"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["arn:aws:s3:::${var.state_bucket}/${var.state_path}/terraform.tfstate"]
  }
  statement {
    sid       = "StateLock"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${var.state_bucket}/${var.state_path}/terraform.tfstate.tflock"]
  }

  # The stack's private values: account ID and people's addresses. Kept apart from the app's own parameters, so its functions
  # can't read them. Written by hand
  statement {
    sid       = "PrivateValues"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${local.regional}:parameter/neon1/deploy/${var.name}"]
  }

  statement {
    sid = "Functions"
    actions = concat(
      ["lambda:UpdateFunctionCode", "lambda:UpdateFunctionConfiguration", "lambda:PutFunctionEventInvokeConfig", "lambda:TagResource"],
      local.bounded ? ["lambda:CreateFunction"] : [],
      # Reserved from the one pool production also draws on
      local.prod ? ["lambda:PutFunctionConcurrency"] : [],
    )
    resources = local.functions
  }

  # An invoke grant goes only to the two AWS services that call these functions, never to an account or the public
  statement {
    sid       = "Invokers"
    actions   = ["lambda:AddPermission"]
    resources = local.functions
    condition {
      test     = "StringEquals"
      variable = "lambda:Principal"
      values   = ["apigateway.amazonaws.com", "events.amazonaws.com"]
    }
  }

  dynamic "statement" {
    for_each = local.bounded ? [1] : []
    content {
      sid       = "Logs"
      actions   = ["logs:CreateLogGroup", "logs:PutRetentionPolicy", "logs:TagResource"]
      resources = concat(local.log_groups, [for arn in local.log_groups : "${arn}:*"])
    }
  }

  dynamic "statement" {
    for_each = local.bounded && local.prod ? [1] : []
    content {
      sid       = "Alarms"
      actions   = ["cloudwatch:PutMetricAlarm", "cloudwatch:TagResource"]
      resources = local.alarms
    }
  }

  dynamic "statement" {
    for_each = local.bounded && local.prod ? [1] : []
    content {
      sid       = "Schedules"
      actions   = ["events:PutRule", "events:PutTargets", "events:TagResource"]
      resources = local.rules
    }
  }

  # Routes, what they call, and the stage. The API's own settings and its authorizer stay out: they decide who gets in
  dynamic "statement" {
    for_each = local.api == "" || local.api == null ? [] : [local.api]
    content {
      sid     = "Routes"
      actions = ["apigateway:POST", "apigateway:PATCH"]
      resources = flatten([for part in ["integrations", "routes", "stages"] : [
        "arn:aws:apigateway:us-east-1::/apis/${statement.value}/${part}",
        "arn:aws:apigateway:us-east-1::/apis/${statement.value}/${part}/*",
      ]])
    }
  }

  # A stage that writes access logs checks their delivery on each change, which AWS allows only on "*"
  dynamic "statement" {
    for_each = var.api_name == "" ? [] : [1]
    content {
      sid       = "ApiLogDelivery"
      actions   = ["logs:CreateLogDelivery", "logs:GetLogDelivery", "logs:UpdateLogDelivery", "logs:ListLogDeliveries", "logs:DescribeResourcePolicies"]
      resources = ["*"]
    }
  }

  # What a function's role may do, only under the ceiling, and the role handed only to the services that run these stacks.
  # A new role is made by hand, because whoever makes one also says who may use it, and so is a queue
  dynamic "statement" {
    for_each = local.bounded ? [1] : []
    content {
      sid       = "BoundedRoles"
      actions   = ["iam:PutRolePolicy"]
      resources = local.roles
      condition {
        test     = "StringEquals"
        variable = "iam:PermissionsBoundary"
        values   = [var.boundary_arn]
      }
    }
  }
  dynamic "statement" {
    for_each = local.bounded ? [1] : []
    content {
      sid       = "PassRoles"
      actions   = ["iam:PassRole"]
      resources = local.roles
      condition {
        test     = "StringEquals"
        variable = "iam:PassedToService"
        values   = ["lambda.amazonaws.com", "states.amazonaws.com", "events.amazonaws.com"]
      }
    }
  }
  dynamic "statement" {
    for_each = local.bounded ? [1] : []
    content {
      sid       = "Workflows"
      actions   = ["states:CreateStateMachine", "states:UpdateStateMachine", "states:TagResource"]
      resources = local.machines
    }
  }

  # The web app's files. An old file stays, so an open page keeps loading its own
  dynamic "statement" {
    for_each = var.files == "" ? [] : [var.files]
    content {
      sid       = "WebFiles"
      actions   = ["s3:PutObject"]
      resources = ["${statement.value}/*"]
    }
  }
  dynamic "statement" {
    for_each = var.files == "" ? [] : [split("/", var.files)[0]]
    content {
      sid       = "WebList"
      actions   = ["s3:ListBucket"]
      resources = [statement.value]
      # A folder in a shared bucket lists only itself
      dynamic "condition" {
        for_each = var.files == statement.value ? [] : [trimprefix(var.files, "${statement.value}/")]
        content {
          test     = "StringLike"
          variable = "s3:prefix"
          values   = ["${condition.value}/*"]
        }
      }
    }
  }
  dynamic "statement" {
    for_each = var.distribution_arn == "" ? [] : [var.distribution_arn]
    content {
      sid       = "WebCache"
      actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
      resources = [statement.value]
    }
  }

  # Asks the function it just shipped for an answer
  dynamic "statement" {
    for_each = var.live_check == "" ? [] : [var.live_check]
    content {
      sid       = "LiveCheck"
      actions   = ["lambda:InvokeFunction"]
      resources = ["arn:aws:lambda:${local.regional}:function:${statement.value}"]
    }
  }

  # Which commit dev runs
  dynamic "statement" {
    for_each = length(var.live_names) == 0 ? [] : [1]
    content {
      sid       = "DevLive"
      actions   = ["ssm:GetParameter", "ssm:PutParameter"]
      resources = [for n in var.live_names : "arn:aws:ssm:${local.regional}:parameter/neon1/dev-live/${n}"]
    }
  }
  # Room in the month's dev deploy budget, which it can't add to
  dynamic "statement" {
    for_each = var.meter ? [1] : []
    content {
      sid       = "AskMeter"
      actions   = ["lambda:InvokeFunction"]
      resources = ["arn:aws:lambda:${local.regional}:function:neon1-dev-budgets-job"]
    }
  }
}


# --- What a plan reads to compare: settings, never records, files, or messages ---

data "aws_iam_policy_document" "look" {
  dynamic "statement" {
    for_each = length(var.parameters) == 0 ? [] : [1]
    content {
      sid       = "Parameters"
      actions   = ["ssm:GetParameter", "ssm:ListTagsForResource"]
      resources = [for p in var.parameters : "arn:aws:ssm:${local.regional}:parameter${p}"]
    }
  }

  statement {
    sid       = "Functions"
    actions   = ["lambda:GetFunction*", "lambda:GetPolicy", "lambda:GetRuntimeManagementConfig", "lambda:ListVersionsByFunction", "lambda:ListTags"]
    resources = concat(local.functions, [for arn in local.functions : "${arn}:*"])
  }

  statement {
    sid       = "Roles"
    actions   = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:SimulatePrincipalPolicy"]
    resources = local.roles
  }

  statement {
    sid       = "Tables"
    actions   = ["dynamodb:DescribeTable", "dynamodb:DescribeContinuousBackups", "dynamodb:DescribeTimeToLive", "dynamodb:ListTagsOfResource"]
    resources = [for n in local.names : "arn:aws:dynamodb:${local.regional}:table/${n}"]
  }

  statement {
    sid = "Buckets"
    actions = [
      "s3:GetBucket*", "s3:GetAccelerateConfiguration", "s3:GetEncryptionConfiguration", "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration", "s3:ListBucket", "s3:ListTagsForResource",
    ]
    resources = ["arn:aws:s3:::${var.prefix}-*"]
  }

  statement {
    sid       = "Alarms"
    actions   = ["cloudwatch:ListTagsForResource"]
    resources = local.alarms
  }

  statement {
    sid       = "Rules"
    actions   = ["events:DescribeRule", "events:ListTargetsByRule", "events:ListTagsForResource"]
    resources = local.rules
  }

  statement {
    sid       = "Queues"
    actions   = ["sqs:GetQueueAttributes", "sqs:GetQueueUrl", "sqs:ListQueueTags"]
    resources = local.queues
  }

  statement {
    sid       = "Workflows"
    actions   = ["states:DescribeStateMachine", "states:ListStateMachineVersions", "states:ListTagsForResource"]
    resources = local.machines
  }

  statement {
    sid       = "LogTags"
    actions   = ["logs:ListTagsForResource"]
    resources = concat(local.log_groups, [for arn in local.log_groups : "${arn}:*"])
  }

  statement {
    sid       = "Topics"
    actions   = ["sns:GetTopicAttributes", "sns:GetSubscriptionAttributes", "sns:ListTagsForResource"]
    resources = ["arn:aws:sns:${local.regional}:${var.prefix}-*"]
  }

  dynamic "statement" {
    for_each = local.api == "" || local.api == null ? [] : [local.api]
    content {
      sid       = "Api"
      actions   = ["apigateway:GET"]
      resources = ["arn:aws:apigateway:us-east-1::/apis/${statement.value}", "arn:aws:apigateway:us-east-1::/apis/${statement.value}/*"]
    }
  }

  # Lists AWS can't narrow by name
  statement {
    sid       = "Lists"
    actions   = ["cloudwatch:DescribeAlarms", "logs:DescribeLogGroups", "ssm:DescribeParameters", "states:ValidateStateMachineDefinition"]
    resources = ["*"]
  }

  dynamic "statement" {
    for_each = [for s in var.reads : s if length(s.resources) > 0]
    content {
      sid       = statement.value.sid
      actions   = statement.value.actions
      resources = statement.value.resources
    }
  }
}


resource "aws_iam_role_policy" "ship" {
  name   = "ship"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.ship.json
}

resource "aws_iam_role_policy" "look" {
  name   = "look"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.look.json
}


output "role_arn" {
  description = "Set as AWS_DEV_DEPLOY_ROLE_ARN or AWS_PROD_DEPLOY_ROLE_ARN in the app's repository."
  value       = aws_iam_role.deploy.arn
}
