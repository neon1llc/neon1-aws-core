# account/sso.tf - Two ways into this account through IAM Identity Center that are not root and not the break-glass key:
# a look-only role for the AWS MCP connector, and a sign-in that steps into the scoped role for daily command-line work. Both belong to one group;
# the person in it is added by hand in the console, so no account is created from here.


data "aws_ssoadmin_instances" "this" {}

data "aws_caller_identity" "current" {}

locals {
  sso_instance   = one(data.aws_ssoadmin_instances.this.arns)
  identity_store = one(data.aws_ssoadmin_instances.this.identity_store_ids)
  iam            = "arn:aws:iam::${data.aws_caller_identity.current.account_id}"
  # Names this account's own stacks use
  own_roles    = [for p in ["neon1-*", "1neon-*", "bright-*"] : "${local.iam}:role/${p}"]
  own_policies = [for p in ["neon1-*", "1neon-*", "bright-*"] : "${local.iam}:policy/${p}"]
  regions      = ["us-east-1", "us-east-2"]
  boundaries   = ["${local.iam}:policy/neon1-boundary-*", "${local.iam}:policy/neon1-tools-*-boundary"]
}


resource "aws_identitystore_group" "operators" {
  identity_store_id = local.identity_store
  display_name      = "neon1-operators"
  description       = "Daily access: the connector's look-only role and the scoped operator role"
}


# --- Connector: sees how things are set up, never what they hold ---

resource "aws_ssoadmin_permission_set" "connector" {
  name             = "neon1-connector-read"
  description      = "AWS MCP connector: configuration only, no data and no changes"
  instance_arn     = local.sso_instance
  session_duration = "PT8H"
}

resource "aws_ssoadmin_managed_policy_attachment" "connector" {
  for_each = toset([
    "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess",
    "arn:aws:iam::aws:policy/SecurityAudit",
    # Lets AWS Sign-In authorize the MCP server for this identity; it grants nothing else
    "arn:aws:iam::aws:policy/AWSMCPSignInOAuthAccessPolicy",
  ])
  instance_arn       = local.sso_instance
  permission_set_arn = aws_ssoadmin_permission_set.connector.arn
  managed_policy_arn = each.value
}

data "aws_iam_policy_document" "connector" {
  # Client files, records, sign-in accounts, secrets and logs stay unreadable whatever the AWS-managed policies later add.
  # Lambda's own read calls are here because they return environment variables
  statement {
    sid    = "NoData"
    effect = "Deny"
    actions = [
      # File names carry client and project names, and queued messages carry their words
      "s3:GetObject*", "s3:ListBucket", "s3:ListBucketVersions", "sqs:ReceiveMessage",
      "dynamodb:GetItem", "dynamodb:BatchGetItem", "dynamodb:Query", "dynamodb:Scan", "dynamodb:PartiQL*", "dynamodb:GetRecords", "dynamodb:ExportTableToPointInTime",
      "ssm:GetParameter*", "secretsmanager:GetSecretValue", "secretsmanager:BatchGetSecretValue", "kms:Decrypt",
      "lambda:GetFunction", "lambda:GetFunctionConfiguration", "lambda:ListFunctions", "lambda:ListVersionsByFunction",
      "cognito-idp:ListUsers", "cognito-idp:ListUsersInGroup", "cognito-idp:AdminGetUser", "cognito-idp:DescribeUserPoolClient",
      "logs:GetLogEvents", "logs:FilterLogEvents", "logs:StartQuery", "logs:GetQueryResults", "logs:StartLiveTail", "logs:GetLogRecord",
      "sts:AssumeRole",
      # CloudFront's configuration returns origin header secrets in plain text
      "cloudfront:GetDistribution", "cloudfront:GetDistributionConfig", "cloudfront:ListDistributions*",
      "cloudfront-keyvaluestore:GetKey", "cloudfront-keyvaluestore:ListKeys",
    ]
    resources = ["*"]
  }
}

resource "aws_ssoadmin_permission_set_inline_policy" "connector" {
  instance_arn       = local.sso_instance
  permission_set_arn = aws_ssoadmin_permission_set.connector.arn
  inline_policy      = data.aws_iam_policy_document.connector.json
}


# --- Operator: daily command-line and Terraform work ---

# The sign-in lands on a role AWS owns, and nothing can attach a policy to that one. So it only steps into
# daily-operator, an ordinary role the Bedrock and dev spend stops can reach (bedrock-guard.tf, dev-guard/)
resource "aws_ssoadmin_permission_set" "operator" {
  name             = "neon1-operator"
  description      = "Daily CLI: steps into the daily-operator role, or the records-keeper role for a named job"
  instance_arn     = local.sso_instance
  session_duration = "PT8H"
}

data "aws_iam_policy_document" "operator" {
  statement {
    sid       = "ReadIdentity"
    actions   = ["iam:Get*", "iam:List*", "iam:Simulate*"]
    resources = ["*"]
  }
  # A role gets permissions only under one of the boundaries, so this role can't make itself a stronger one
  statement {
    sid       = "RolesUnderABoundary"
    actions   = ["iam:CreateRole", "iam:PutRolePolicy", "iam:AttachRolePolicy", "iam:PutRolePermissionsBoundary"]
    resources = local.own_roles
    condition {
      test     = "ArnLike"
      variable = "iam:PermissionsBoundary"
      values   = local.boundaries
    }
  }
  statement {
    sid       = "KeepOwnRoles"
    actions   = ["iam:DeleteRole", "iam:DeleteRolePolicy", "iam:DetachRolePolicy", "iam:UpdateRole", "iam:UpdateRoleDescription", "iam:TagRole", "iam:UntagRole"]
    resources = local.own_roles
  }
  # Only these services may be handed these roles
  statement {
    sid       = "HandRolesToServices"
    actions   = ["iam:PassRole"]
    resources = local.own_roles
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com", "scheduler.amazonaws.com", "events.amazonaws.com", "apigateway.amazonaws.com", "ses.amazonaws.com"]
    }
  }
  statement {
    sid       = "OwnPolicies"
    actions   = ["iam:CreatePolicy", "iam:CreatePolicyVersion", "iam:DeletePolicyVersion", "iam:DeletePolicy", "iam:TagPolicy", "iam:UntagPolicy"]
    resources = local.own_policies
  }
  # The stop and spend-ceiling policies are attached to identities with no boundary, so editing one would
  # hand out whatever was written into it
  statement {
    sid       = "AttachedPoliciesAreFixed"
    effect    = "Deny"
    actions   = ["iam:CreatePolicyVersion", "iam:SetDefaultPolicyVersion", "iam:DeletePolicyVersion", "iam:DeletePolicy"]
    resources = ["${local.iam}:policy/neon1-dev-spend-stop*", "${local.iam}:policy/neon1-bedrock-deny"]
  }
  # The Bedrock stop holds only while its policy stays attached and the parts that attach it stay whole. The
  # dev stop is left liftable from here on purpose (make dev-lift)
  statement {
    sid       = "BedrockStopStaysOn"
    effect    = "Deny"
    actions   = ["iam:DetachRolePolicy", "iam:DetachUserPolicy"]
    resources = ["*"]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = ["${local.iam}:policy/neon1-bedrock-deny"]
    }
  }
  statement {
    sid    = "StopRolesAreFixed"
    effect = "Deny"
    actions = [
      "iam:DeleteRole", "iam:DeleteRolePolicy", "iam:PutRolePolicy", "iam:AttachRolePolicy", "iam:DetachRolePolicy",
      "iam:PutRolePermissionsBoundary", "iam:UpdateRole",
    ]
    resources = ["${local.iam}:role/neon1-eval", "${local.iam}:role/neon1-budget-action"]
  }
  statement {
    sid       = "BedrockBudgetIsFixed"
    effect    = "Deny"
    actions   = ["budgets:ModifyBudget", "budgets:ExecuteBudgetAction", "budgets:UpdateBudgetAction", "budgets:DeleteBudgetAction"]
    resources = ["arn:aws:budgets::${data.aws_caller_identity.current.account_id}:budget/neon1-bedrock-*"]
  }
  # neon1 runs in us-east-1, with a few rules in us-east-2. Anywhere else, daily work may only tend the log groups
  # Lambda@Edge writes where CloudFront runs it (scripts/edge-log-retention.sh) and look, without changing anything. Global services
  # (IAM, CloudFront, Route 53, billing) answer from us-east-1, so they need no exception
  statement {
    sid    = "OnlyOurRegions"
    effect = "Deny"
    not_actions = [
      "ec2:DescribeRegions", "sts:GetCallerIdentity",
      "logs:DescribeLogGroups", "logs:DescribeLogStreams", "logs:CreateLogGroup", "logs:PutRetentionPolicy",
      "logs:TagResource", "logs:ListTagsForResource", "logs:FilterLogEvents", "logs:GetLogEvents", "logs:StartQuery",
      "logs:GetQueryResults", "cloudwatch:GetMetricData", "cloudwatch:ListMetrics",
      "bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream",
      # Looking for things that shouldn't be there
      "ec2:Describe*", "lambda:List*", "s3:List*", "dynamodb:List*", "kms:List*", "kms:Describe*", "backup:List*",
      "backup:Describe*", "cloudtrail:LookupEvents", "cloudtrail:Describe*", "tag:GetResources",
    ]
    resources = ["*"]
    condition {
      test     = "StringNotEquals"
      variable = "aws:RequestedRegion"
      values   = local.regions
    }
  }
  # A us. inference profile may answer from any US region, and the request is judged there
  statement {
    sid       = "BedrockStaysInTheUS"
    effect    = "Deny"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = ["*"]
    condition {
      test     = "StringNotLike"
      variable = "aws:RequestedRegion"
      values   = ["us-*"]
    }
  }
  # The account's security emails (security-alerts.tf) can't be switched off from daily work
  statement {
    sid       = "SecurityAlertsStay"
    effect    = "Deny"
    actions   = ["events:DeleteRule", "events:DisableRule", "events:PutRule", "events:RemoveTargets", "events:PutTargets"]
    resources = ["arn:aws:events:*:${data.aws_caller_identity.current.account_id}:rule/neon1-account-security-*"]
  }
  statement {
    sid    = "SecurityTopicStays"
    effect = "Deny"
    actions = [
      "sns:DeleteTopic", "sns:SetTopicAttributes", "sns:Unsubscribe", "sns:RemovePermission", "sns:AddPermission",
      "sns:SetSubscriptionAttributes", "sns:PutDataProtectionPolicy",
    ]
    resources = ["arn:aws:sns:*:${data.aws_caller_identity.current.account_id}:neon1-account-security"]
  }
  # Nor can the two checks on production (product_check.tf, drift.tf) be changed or stopped, or the daily one's memory edited
  statement {
    sid    = "ChecksStay"
    effect = "Deny"
    actions = [
      "lambda:UpdateFunctionCode", "lambda:UpdateFunctionConfiguration", "lambda:DeleteFunction", "lambda:RemovePermission",
      "lambda:PutFunctionConcurrency", "lambda:PutFunctionEventInvokeConfig", "lambda:UpdateFunctionEventInvokeConfig",
      "events:DeleteRule", "events:DisableRule", "events:PutRule", "events:RemoveTargets", "events:PutTargets",
      "cloudwatch:DeleteAlarms", "cloudwatch:DisableAlarmActions", "cloudwatch:PutMetricAlarm", "cloudwatch:SetAlarmState",
      "s3:PutObject*", "s3:DeleteObject*",
    ]
    resources = concat([for name in ["neon1-drift", "neon1-product-check"] : "arn:aws:lambda:us-east-1:${data.aws_caller_identity.current.account_id}:function:${name}*"],
      [for name in ["neon1-drift", "neon1-product-check"] : "arn:aws:events:us-east-1:${data.aws_caller_identity.current.account_id}:rule/${name}"],
      [for name in ["neon1-drift", "neon1-product-check"] : "arn:aws:cloudwatch:us-east-1:${data.aws_caller_identity.current.account_id}:alarm:${name}*"],
    ["arn:aws:s3:::neon1-tfstate/drift/*"])
  }
  # Nor can the key the alert topics are encrypted with
  statement {
    sid       = "AlertKeyStays"
    effect    = "Deny"
    actions   = ["kms:PutKeyPolicy", "kms:DisableKey", "kms:ScheduleKeyDeletion", "kms:CreateGrant"]
    resources = [aws_kms_key.cost_alerts.arn]
  }
  statement {
    sid       = "AlertKeyNameStays"
    effect    = "Deny"
    actions   = ["kms:UpdateAlias", "kms:DeleteAlias"]
    resources = ["arn:aws:kms:*:${data.aws_caller_identity.current.account_id}:alias/neon1-cost-alerts"]
  }
  # The audit trail's own bucket can be read and never changed
  statement {
    sid       = "AuditLogsStay"
    effect    = "Deny"
    actions   = ["s3:Delete*", "s3:Put*", "s3:BypassGovernanceRetention"]
    resources = ["arn:aws:s3:::neon1-audit-trail", "arn:aws:s3:::neon1-audit-trail/*"]
  }
  # Locked records anywhere stay locked: lifting a lock is the records-keeper role's job (records_keeper.tf)
  statement {
    sid       = "RecordLocksStay"
    effect    = "Deny"
    actions   = ["s3:BypassGovernanceRetention"]
    resources = ["*"]
  }
  # Deleting a backup, or lifting the lock that protects it, takes full admin. Changing what is backed up and when
  # is the records-keeper role's job
  statement {
    sid    = "BackupsStay"
    effect = "Deny"
    actions = [
      "backup:DeleteBackupVaultLockConfiguration", "backup:PutBackupVaultLockConfiguration", "backup:DeleteRecoveryPoint",
      "backup:UpdateRecoveryPointLifecycle", "backup:DisassociateRecoveryPoint", "backup:DeleteBackupVault",
      "backup:DeleteBackupPlan", "backup:UpdateBackupPlan", "backup:DeleteBackupSelection", "backup:StopBackupJob",
      "backup:PutBackupVaultAccessPolicy", "backup:DeleteBackupVaultAccessPolicy", "backup:UpdateRegionSettings",
    ]
    resources = ["*"]
  }
  # Every function is reached through CloudFront or a named AWS service, never by its own public address
  statement {
    sid       = "NoFunctionAddresses"
    effect    = "Deny"
    actions   = ["lambda:CreateFunctionUrlConfig", "lambda:UpdateFunctionUrlConfig"]
    resources = ["*"]
  }
  statement {
    sid       = "NoOpenInvoke"
    effect    = "Deny"
    actions   = ["lambda:AddPermission"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "lambda:Principal"
      values   = ["*"]
    }
  }
  # The ceilings, the people, the audit trail, and the account itself need full admin
  statement {
    sid       = "BoundariesAreFixed"
    effect    = "Deny"
    actions   = ["iam:CreatePolicy", "iam:CreatePolicyVersion", "iam:SetDefaultPolicyVersion", "iam:DeletePolicyVersion", "iam:DeletePolicy"]
    resources = local.boundaries
  }
  statement {
    sid    = "NotDailyWork"
    effect = "Deny"
    actions = [
      "iam:CreateUser", "iam:CreateAccessKey", "iam:CreateLoginProfile", "iam:UpdateAssumeRolePolicy", "iam:DeleteRolePermissionsBoundary",
      "organizations:*", "account:*", "sso:*", "sso-directory:*", "identitystore:*", "aws-portal:*", "payments:*",
      "cloudtrail:StopLogging", "cloudtrail:DeleteTrail", "cloudtrail:UpdateTrail", "cloudtrail:PutEventSelectors", "access-analyzer:DeleteAnalyzer",
    ]
    resources = ["*"]
  }
}

# Signing in grants one thing: stepping into the daily role
data "aws_iam_policy_document" "operator_step" {
  statement {
    actions   = ["sts:AssumeRole"]
    resources = [aws_iam_role.daily.arn, aws_iam_role.records_keeper.arn]
  }
}

resource "aws_ssoadmin_permission_set_inline_policy" "operator" {
  instance_arn       = local.sso_instance
  permission_set_arn = aws_ssoadmin_permission_set.operator.arn
  inline_policy      = data.aws_iam_policy_document.operator_step.json
}

# Only the operator sign-in may take the role. Its name is outside neon1-*, so the role can't edit itself
data "aws_iam_policy_document" "daily_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["${local.iam}:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values   = ["${local.iam}:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_neon1-operator_*", "${local.iam}:role/aws-reserved/sso.amazonaws.com/*/AWSReservedSSO_neon1-operator_*"]
    }
  }
}

resource "aws_iam_role" "daily" {
  name               = "daily-operator"
  description        = "Daily CLI: everything but identity, account and audit controls"
  assume_role_policy = data.aws_iam_policy_document.daily_assume.json
}

resource "aws_iam_role_policy_attachment" "daily" {
  role       = aws_iam_role.daily.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

resource "aws_iam_role_policy" "daily" {
  name   = "limits"
  role   = aws_iam_role.daily.id
  policy = data.aws_iam_policy_document.operator.json
}


# The group holds both roles in this account; being in the group is the only way to get either
resource "aws_ssoadmin_account_assignment" "operators" {
  for_each = {
    connector = aws_ssoadmin_permission_set.connector.arn
    operator  = aws_ssoadmin_permission_set.operator.arn
  }
  instance_arn       = local.sso_instance
  permission_set_arn = each.value
  principal_id       = aws_identitystore_group.operators.group_id
  principal_type     = "GROUP"
  target_id          = data.aws_caller_identity.current.account_id
  target_type        = "AWS_ACCOUNT"
}
