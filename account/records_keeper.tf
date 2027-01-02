# account/records_keeper.tf - The role for the few jobs daily work leaves alone: lifting a lock on a stored record
# and changing what the backups cover. The operator sign-in steps into it by name, for an hour, and each
# time it is taken the owner is emailed (the keeper rule below, through security-alerts.tf's topic).


resource "aws_iam_role" "records_keeper" {
  name                 = "records-keeper"
  description          = "Lift a record lock or change the backup plan; every use is emailed"
  assume_role_policy   = data.aws_iam_policy_document.daily_assume.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "records_keeper" {
  statement {
    sid       = "FindRecords"
    actions   = ["s3:ListAllMyBuckets", "s3:ListBucket", "s3:ListBucketVersions", "s3:GetBucketObjectLockConfiguration", "s3:GetObjectRetention", "s3:GetObjectVersion"]
    resources = ["*"]
  }
  statement {
    sid       = "LiftALock"
    actions   = ["s3:BypassGovernanceRetention", "s3:PutObjectRetention", "s3:DeleteObjectVersion"]
    resources = ["arn:aws:s3:::*/*"]
  }
  statement {
    sid = "ChangeBackups"
    actions = [
      "backup:Get*", "backup:List*", "backup:Describe*",
      "backup:UpdateBackupPlan", "backup:DeleteBackupPlan", "backup:CreateBackupSelection", "backup:DeleteBackupSelection", "backup:StopBackupJob",
    ]
    resources = ["*"]
  }
  # The selection hands AWS Backup its own role
  statement {
    sid       = "HandBackupItsRole"
    actions   = ["iam:PassRole"]
    resources = local.own_roles
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["backup.amazonaws.com"]
    }
  }
  # The audit trail's own bucket is never changed, from here either
  statement {
    sid       = "AuditLogsStay"
    effect    = "Deny"
    actions   = ["s3:Delete*", "s3:Put*", "s3:BypassGovernanceRetention"]
    resources = ["arn:aws:s3:::neon1-audit-trail", "arn:aws:s3:::neon1-audit-trail/*"]
  }
}

resource "aws_iam_role_policy" "records_keeper" {
  name   = "records"
  role   = aws_iam_role.records_keeper.id
  policy = data.aws_iam_policy_document.records_keeper.json
}


# How a role's trust can name someone other than one of this account's own services: another AWS identity, an outside
# sign-in provider, everyone, or one of the two AWS services that hand a role to machines outside AWS. A backslash before the
# star makes it a plain one
locals {
  open_trusts    = ["*\"AWS\"*", "*\"Federated\"*"]
  everyone_trust = "*\"\\*\"*"                                                          # in the rule "anyone" (security-alerts.tf)
  machine_trusts = ["*rolesanywhere.amazonaws.com*", "*credentials.iot.amazonaws.com*"] # in the rule "machines" there
}

# The production sign-in pool 1NEON and bright share, and the changes to it that neither app makes in daily use. One of them,
# AdminSetUserPassword, 1NEON does make after someone says "This wasn't me" (its after-report function), and that is worth an
# email too. Admin's own pool is watched by its production stack (neon1-admin, infra/modules/security-events)
data "aws_cognito_user_pools" "portal_prod" {
  name = "1neon-prod"
}

locals {
  signin_changes = [
    "UpdateUserPool", "DeleteUserPool", "SetUserPoolMfaConfig", "CreateUserPoolClient", "UpdateUserPoolClient", "DeleteUserPoolClient",
    "CreateIdentityProvider", "UpdateIdentityProvider", "DeleteIdentityProvider", "AdminLinkProviderForUser",
    "AdminSetUserPassword", "AdminResetUserPassword", "AdminUpdateUserAttributes",
    "CreateUserPoolDomain", "UpdateUserPoolDomain", "SetRiskConfiguration", "AddCustomAttributes", "CreateGroup", "UpdateGroup",
  ]
}

# Everything the keeper rule emails besides the role being taken, kept apart so a test can read it before anything exists
locals {
  keeper_watch = [
    { source = ["aws.iam"], detail = { eventName = ["CreateRole"], requestParameters = { assumeRolePolicyDocument = [for trust in local.open_trusts : { wildcard = trust }] } } },
    { source = ["aws.cognito-idp"], detail = { eventName = local.signin_changes, requestParameters = { userPoolId = data.aws_cognito_user_pools.portal_prod.ids } } },
    { source = ["aws.backup"], detail = { eventName = ["UpdateBackupPlan", "DeleteBackupSelection", "StopBackupJob"] } },
    { source = ["aws.dynamodb"], detail = { eventName = ["UpdateContinuousBackups"] } },
    { source = ["aws.lambda"], detail = { eventName = [{ prefix = "CreateFunctionUrlConfig" }, { prefix = "UpdateFunctionUrlConfig" }] } },
  ]
}

# Taking the role, and the few daily-work events that change who can get in or what is kept, are emailed like
# the account's other security events
resource "aws_cloudwatch_event_rule" "keeper" {
  name        = "${local.security_alerts}-keeper"
  description = "The records-keeper role taken, new roles others may use, and changes to backups, production sign-in, and how functions are reached"

  event_pattern = jsonencode({
    "detail-type" = ["AWS API Call via CloudTrail"]
    "$or" = concat([
      { source = ["aws.sts"], detail = { eventName = ["AssumeRole"], requestParameters = { roleArn = [aws_iam_role.records_keeper.arn] } } },
    ], local.keeper_watch)
  })

  lifecycle {
    # An empty list is not a pattern EventBridge takes, and two pools would mean the name no longer says which is production's
    precondition {
      condition     = length(data.aws_cognito_user_pools.portal_prod.ids) == 1
      error_message = "Expected exactly one sign-in pool named 1neon-prod. If it was renamed or made again, change the name here in the same release."
    }
  }
}

resource "aws_cloudwatch_event_target" "keeper" {
  rule      = aws_cloudwatch_event_rule.keeper.name
  target_id = "email"
  arn       = aws_sns_topic.security.arn

  input_transformer {
    input_paths = {
      what   = "$.detail.eventName"
      source = "$.detail.eventSource"
      who    = "$.detail.userIdentity.arn"
      from   = "$.detail.sourceIPAddress"
      when   = "$.detail.eventTime"
      failed = "$.detail.errorCode"
    }
    input_template = "\"neon1 AWS account: <what> (<source>) at <when>. By <who> from <from>. Error, if it was refused: <failed>. If this wasn't you, follow the incident response plan: disable the key or session first, delete nothing.\""
  }
}
