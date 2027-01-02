# github/chat.tf - The role the neon1-chat repository uses to apply its Terraform, which also
# ships the function code.


# Every name the chat stack creates starts with this
locals {
  chat_prefix = "neon1-chat-prod"
}


# Assumable only by workflow runs on neon1-chat's main (the shared trust document in main.tf)
resource "aws_iam_role" "chat_terraform" {
  name               = "github-neon1-chat-terraform"
  description        = "GitHub Actions Terraform runs for ${local.repos.chat_terraform}"
  assume_role_policy = data.aws_iam_policy_document.trust["chat_terraform"].json
}


# Everything infra/ in neon1-chat creates, each scoped to its names where AWS allows
data "aws_iam_policy_document" "chat_terraform" {
  # A workflow can't open a function to the internet or another account: invoke grants go only to the
  # AWS services this stack wires up, and no function URL is made. Trust policies are set when a role is
  # created and otherwise change only by hand, so a workflow can't hand a function role to an outside account
  statement {
    sid       = "NoPublicFunctions"
    effect    = "Deny"
    actions   = ["lambda:AddPermission"]
    resources = ["*"]
    condition {
      test     = "StringNotEquals"
      variable = "lambda:Principal"
      values   = ["apigateway.amazonaws.com", "events.amazonaws.com", "cognito-idp.amazonaws.com", "sns.amazonaws.com"]
    }
  }
  statement {
    sid       = "NoFunctionUrls"
    effect    = "Deny"
    actions   = ["lambda:CreateFunctionUrlConfig", "lambda:UpdateFunctionUrlConfig"]
    resources = ["*"]
  }

  # Listing the state bucket can't be scoped to a prefix
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [local.state_arn]
  }

  # State for neon1-chat/* only
  statement {
    sid       = "State"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_arn}/neon1-chat/*"]
  }

  # The counters table, the function, and its log group
  statement {
    sid     = "Resources"
    actions = ["dynamodb:*", "lambda:*", "logs:*"]
    resources = [
      "arn:aws:dynamodb:us-east-1:${local.account}:table/${local.chat_prefix}",
      "arn:aws:lambda:us-east-1:${local.account}:function:${local.chat_prefix}",
      "arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/${local.chat_prefix}*",
      "arn:aws:logs:us-east-1:${local.account}:log-group:/aws/apigateway/${local.chat_prefix}*",
    ]
  }

  # The API's access log: CloudWatch Logs authorizes log delivery only on "*"
  statement {
    sid = "ApiLogDelivery"
    actions = [
      "logs:CreateLogDelivery", "logs:GetLogDelivery", "logs:UpdateLogDelivery", "logs:DeleteLogDelivery", "logs:ListLogDeliveries",
      "logs:PutResourcePolicy", "logs:DescribeResourcePolicies",
    ]
    resources = ["*"]
  }

  # Service alarms: their email topic, the alarms themselves, and reading alarm state
  statement {
    sid       = "Alerts"
    actions   = ["sns:*", "cloudwatch:PutMetricAlarm", "cloudwatch:DeleteAlarms", "cloudwatch:TagResource", "cloudwatch:UntagResource", "cloudwatch:ListTagsForResource"]
    resources = ["arn:aws:sns:us-east-1:${local.account}:${local.chat_prefix}-*", "arn:aws:cloudwatch:us-east-1:${local.account}:alarm:${local.chat_prefix}-*"]
  }

  # The stack's own schedules, such as its canary. A rule here runs on the clock and never listens for events, and it
  # calls Neo's function and nothing else
  statement {
    sid = "Schedules"
    actions = [
      "events:DescribeRule", "events:DeleteRule", "events:RemoveTargets", "events:ListTargetsByRule",
      "events:TagResource", "events:UntagResource", "events:ListTagsForResource",
    ]
    resources = ["arn:aws:events:us-east-1:${local.account}:rule/${local.chat_prefix}-*"]
  }

  statement {
    sid       = "ScheduleRules"
    actions   = ["events:PutRule"]
    resources = ["arn:aws:events:us-east-1:${local.account}:rule/${local.chat_prefix}-*"]
    condition {
      test     = "Null"
      variable = "events:source"
      values   = ["true"]
    }
    condition {
      test     = "Null"
      variable = "events:detail-type"
      values   = ["true"]
    }
  }
  statement {
    sid       = "ScheduleTargets"
    actions   = ["events:PutTargets"]
    resources = ["arn:aws:events:us-east-1:${local.account}:rule/${local.chat_prefix}-*"]
    condition {
      test     = "ForAllValues:ArnEquals"
      variable = "events:TargetArn"
      values   = ["arn:aws:lambda:us-east-1:${local.account}:function:${local.chat_prefix}"]
    }
  }

  # Alarm reads can't be scoped by name
  statement {
    sid       = "AlarmRead"
    actions   = ["cloudwatch:Describe*", "cloudwatch:List*"]
    resources = ["*"]
  }

  # The function's own role; no other IAM. Reading, tagging, removing a policy, and deleting
  # can't widen what a bounded role can do
  statement {
    sid = "FunctionRole"
    actions = [
      "iam:DeleteRole", "iam:GetRole", "iam:TagRole", "iam:UntagRole",
      "iam:GetRolePolicy", "iam:DeleteRolePolicy", "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
    ]
    resources = ["arn:aws:iam::${local.account}:role/${local.chat_prefix}"]
  }

  # Creating the role or writing its policy only with the chat boundary on it (boundaries.tf)
  statement {
    sid       = "BoundedFunctionRole"
    actions   = ["iam:CreateRole", "iam:PutRolePolicy", "iam:PutRolePermissionsBoundary"]
    resources = ["arn:aws:iam::${local.account}:role/${local.chat_prefix}"]
    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.boundary_chat.arn]
    }
  }

  # The boundary never comes off, and no managed policy can be attached around it
  statement {
    sid       = "KeepBoundary"
    effect    = "Deny"
    actions   = ["iam:DeleteRolePermissionsBoundary", "iam:AttachRolePolicy"]
    resources = ["arn:aws:iam::${local.account}:role/${local.chat_prefix}"]
  }

  # That role may only be handed to Lambda
  statement {
    sid       = "PassFunctionRole"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.account}:role/${local.chat_prefix}"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  # The chat's HTTP API and everything under it, plus creating and listing APIs (no ID yet) and tags.
  # HTTP APIs have generated IDs, so the ID comes from chat_api_id
  statement {
    sid       = "Api"
    actions   = ["apigateway:*"]
    resources = ["arn:aws:apigateway:us-east-1::/apis", "arn:aws:apigateway:us-east-1::/apis/${var.chat_api_id}", "arn:aws:apigateway:us-east-1::/apis/${var.chat_api_id}/*", "arn:aws:apigateway:us-east-1::/tags/*"]
  }

  # Its parameters, budget, and the reads Terraform's refresh needs
  statement {
    sid       = "Parameters"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:PutParameter", "ssm:DeleteParameter", "ssm:AddTagsToResource", "ssm:ListTagsForResource"]
    resources = ["arn:aws:ssm:us-east-1:${local.account}:parameter/neon1-chat/*"]
  }

  statement {
    sid       = "Budget"
    actions   = ["budgets:*"]
    resources = ["arn:aws:budgets::${local.account}:budget/${local.chat_prefix}"]
  }

  statement {
    sid       = "Describe"
    actions   = ["logs:DescribeLogGroups", "ssm:DescribeParameters"]
    resources = ["*"]
  }
}


# The chat stack's permissions above, inline on the role
resource "aws_iam_role_policy" "chat_terraform" {
  name   = "terraform"
  role   = aws_iam_role.chat_terraform.id
  policy = data.aws_iam_policy_document.chat_terraform.json
}


# Set as AWS_TERRAFORM_ROLE_ARN in neon1llc/neon1-chat
output "chat_terraform_role_arn" {
  description = "Role neon1-chat's Terraform runs assume"
  value       = aws_iam_role.chat_terraform.arn
}
