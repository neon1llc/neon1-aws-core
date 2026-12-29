# github/plan.tf - The read-only role this repository plans its stacks with, from main, a pull request, or a version tag.


# Pull requests, scheduled and manual runs on main, and the stacks main doesn't apply plan with this role; only a version tag's site and DNS applies use the one above.
# Fork pull requests get no OIDC token, so only people who can push here can assume it
data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    # terraform.yml runs on main (push, schedule, manual) and on pull requests into main; the pull request
    # subject names no base branch. A version tag plans the stacks it doesn't apply
    condition {
      test     = "StringLike"
      variable = "${local.oidc_host}:sub"
      values = [
        "repo:${local.repos.terraform}:ref:refs/heads/main",
        "repo:${local.repos.terraform}:ref:refs/tags/v*",
        "repo:${local.repos.terraform}:pull_request",
      ]
    }
  }
}


# Read-only plans, assumable from main and from pull requests of this repository
resource "aws_iam_role" "plan" {
  name               = "github-neon1-infra-plan"
  description        = "GitHub Actions Terraform plans for ${local.repos.terraform}, read only"
  assume_role_policy = data.aws_iam_policy_document.plan_trust.json
}


# Refreshing these stacks reads across many services, so the role takes AWS's read-only policy, and the policy
# below denies the stored values and data that policy would also open
resource "aws_iam_role_policy_attachment" "plan_read" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}


# A plan takes each stack's lock file and reads its state; nothing else is written
data "aws_iam_policy_document" "plan" {
  statement {
    sid       = "StateLock"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state_arn}/*.tflock"]
  }

  # Only the parameters these stacks read or manage. The origin headers are among them: CloudFront sends
  # them, so a plan of the sites has to compare them
  statement {
    sid           = "NoOtherParameters"
    effect        = "Deny"
    actions       = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath", "ssm:GetParameterHistory"]
    not_resources = [for name in local.plan_parameters : "arn:aws:ssm:us-east-1:${local.account}:parameter${name}"]
  }

  # These stacks' own state and locks; no other stack's state, and no stored object
  statement {
    sid           = "NoOtherObjects"
    effect        = "Deny"
    actions       = ["s3:GetObject", "s3:GetObjectVersion"]
    not_resources = flatten([for stack in local.plan_stacks : ["${local.state_arn}/${stack}/terraform.tfstate", "${local.state_arn}/${stack}/terraform.tfstate.tflock"]])
  }

  # Records, secrets, logs, messages, and people, which no plan reads
  statement {
    sid    = "NoData"
    effect = "Deny"
    actions = [
      "dynamodb:BatchGetItem", "dynamodb:GetItem", "dynamodb:GetRecords", "dynamodb:PartiQLSelect", "dynamodb:Query", "dynamodb:Scan",
      "secretsmanager:BatchGetSecretValue", "secretsmanager:GetSecretValue",
      "logs:FilterLogEvents", "logs:GetLogEvents", "logs:GetLogRecord", "logs:GetQueryResults", "logs:StartLiveTail", "logs:StartQuery",
      "cognito-idp:AdminGetUser", "cognito-idp:AdminListGroupsForUser", "cognito-idp:AdminListUserAuthEvents", "cognito-idp:ListUsers", "cognito-idp:ListUsersInGroup",
      "identitystore:DescribeUser", "identitystore:ListUsers",
      "sqs:ReceiveMessage", "kinesis:GetRecords",
      # Edge stores hold the dev gate's cookie-signing key; Terraform owns the stores, never their keys
      "cloudfront-keyvaluestore:GetKey", "cloudfront-keyvaluestore:ListKeys",
    ]
    resources = ["*"]
  }
}


# The stacks a plan refreshes and the parameters they read, for the deny statements above
locals {
  # Each stack's state path, which isn't always its folder's name. backup-account isn't here: planning it means
  # stepping into the backup account, which only the full administrator can do
  plan_stacks = [
    "access-logs", "account", "catchall", "credits/dev", "dev-guard", "dns", "edge-dev", "github",
    "signup-guard/dev", "signup-guard/prod", "site", "tally", "tools",
  ]
  plan_parameters = concat(
    [for name in ["bucket", "store_arn", "distribution_id", "distribution_arn", "gate_client_id"] : "/neon1-site/dev/${name}"],
    flatten([for env in ["prod", "dev"] : [for name in ["api_domain", "origin_secret"] : "/neon1-chat/${env}/${name}"]]),
    # Visitor monitoring's origin, read by site (prod) and edge-dev (dev); bright's, the same
    flatten([for env in ["prod", "dev"] : [for name in ["api_domain", "origin-secret"] : "/neon1-amplify/${env}/${name}"]]),
    flatten([for env in ["prod", "dev"] : [for name in ["api_domain", "origin_secret"] : "/bright/${env}/${name}"]]),
    ["/1neon/dev/sms/sender_arn", "/neon1/dev-guard/state"],
    [for name in ["worker", "stop"] : "/neon1-aws-core/tools/${name}_boundary_arn"],
    flatten([for env in ["prod", "dev"] : [for name in ["app_bucket_domain", "api_domain", "origin_secret"] : "/1neon/${env}/${name}"]]),
  )
}


# The lock-and-deny policy above, inline on the plan role
resource "aws_iam_role_policy" "plan" {
  name   = "plan"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan.json
}
