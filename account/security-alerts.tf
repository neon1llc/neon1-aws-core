# account/security-alerts.tf - Emails the owner about the few account events that are never routine: root in use,
# new ways in, and anything that weakens the audit trail, the backups, or these alerts. It lives in the
# account stack and emails directly, so it depends on no app. The admin portal keeps its own, wider set for display.

locals {
  security_alerts = "neon1-account-security"
  security_rules = {
    # Root in use, new people or keys, lost second factors, lifted boundaries, new sign-in sources, and the organization
    access = {
      "$or" = [
        { detail = { userIdentity = { type = ["Root"] } } },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.iam"]
          detail = { eventName = [
            "CreateUser", "CreateAccessKey", "CreateLoginProfile", "UpdateLoginProfile", "AttachUserPolicy",
            "PutUserPolicy", "AddUserToGroup", "DeactivateMFADevice", "DeleteVirtualMFADevice",
            "DeleteUserPermissionsBoundary", "DeleteRolePermissionsBoundary", "UpdateAssumeRolePolicy",
            "CreateSAMLProvider", "CreateOpenIDConnectProvider", "DeleteAccountPasswordPolicy",
          ] }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.sso"]
          detail        = { eventName = ["CreateAccountAssignment", "CreatePermissionSet", "PutInlinePolicyToPermissionSet", "AttachManagedPolicyToPermissionSet"] }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.sso-directory", "aws.identitystore"]
          detail        = { eventName = ["CreateUser", "DeleteMfaDeviceForUser", "AddMemberToGroup", "CreateGroupMembership"] }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.organizations"]
          detail = { eventName = [
            "LeaveOrganization", "DeleteOrganization", "CreateAccount", "InviteAccountToOrganization",
            "RemoveAccountFromOrganization", "DeletePolicy", "DetachPolicy", "UpdatePolicy",
          ] }
        },
      ]
    }
    # The record of what happened, the copies, the stops, and these alerts themselves
    records = {
      "$or" = [
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.cloudtrail"]
          detail        = { eventName = ["StopLogging", "DeleteTrail", "UpdateTrail", "PutEventSelectors"] }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.s3"]
          detail = {
            eventName = [
              "DeleteBucket", "DeleteBucketPolicy", "PutBucketPolicy", "PutBucketVersioning", "PutBucketLifecycle",
              "PutObjectLockConfiguration", "PutBucketPublicAccessBlock", "DeleteBucketPublicAccessBlock",
            ]
            requestParameters = { bucketName = [local.bucket_name, "neon1-tfstate"] }
          }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.kms"]
          detail        = { eventName = ["DisableKey", "ScheduleKeyDeletion"] }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.backup"]
          detail = { eventName = [
            "DeleteBackupVault", "DeleteBackupVaultLockConfiguration", "DeleteBackupVaultAccessPolicy",
            "DeleteBackupPlan", "DeleteRecoveryPoint",
          ] }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.iam"]
          detail = {
            eventName         = ["DeletePolicy"]
            requestParameters = { policyArn = [{ wildcard = "*:policy/neon1-boundary-*" }, { wildcard = "*:policy/neon1-*-boundary" }, { wildcard = "*:policy/neon1-dev-spend-stop*" }, { wildcard = "*:policy/neon1-bedrock-deny" }] }
          }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.events"]
          detail        = { eventName = ["DisableRule", "DeleteRule", "RemoveTargets"], requestParameters = { name = [{ prefix = "${local.security_alerts}-" }] } }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.sns"]
          detail        = { eventName = ["DeleteTopic", "SetTopicAttributes"], requestParameters = { topicArn = [{ suffix = ":${local.security_alerts}" }] } }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.sns"]
          detail        = { eventName = ["Unsubscribe"], requestParameters = { subscriptionArn = [{ wildcard = "*:${local.security_alerts}:*" }] } }
        },
      ]
    }
  }
}

# Shares the cost alerts' key (its policy lets EventBridge use it), so the topic costs nothing more each month
resource "aws_sns_topic" "security" {
  name              = local.security_alerts
  kms_master_key_id = aws_kms_key.cost_alerts.arn
}

# Only these rules may publish
resource "aws_sns_topic_policy" "security" {
  arn = aws_sns_topic.security.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "RulesPublish"
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.security.arn
      Condition = { ArnLike = { "aws:SourceArn" = "arn:aws:events:us-east-1:${local.account}:rule/${local.security_alerts}-*" } }
    }]
  })
}

# Straight to the inboxes, with nothing of neon1's in between to fail. Each address confirms once by email
resource "aws_sns_topic_subscription" "security" {
  for_each = toset(var.alert_emails)

  topic_arn = aws_sns_topic.security.arn
  protocol  = "email"
  endpoint  = each.value
}

resource "aws_cloudwatch_event_rule" "security" {
  for_each = local.security_rules

  name          = "${local.security_alerts}-${each.key}"
  description   = "Account events that are never routine (${each.key}), emailed to the owner"
  event_pattern = jsonencode(each.value)
}

resource "aws_cloudwatch_event_target" "security" {
  for_each = local.security_rules

  rule      = aws_cloudwatch_event_rule.security[each.key].name
  target_id = "email"
  arn       = aws_sns_topic.security.arn

  input_transformer {
    input_paths = {
      what   = "$.detail.eventName"
      source = "$.detail.eventSource"
      kind   = "$.detail.userIdentity.type"
      who    = "$.detail.userIdentity.arn"
      from   = "$.detail.sourceIPAddress"
      when   = "$.detail.eventTime"
      region = "$.detail.awsRegion"
      failed = "$.detail.errorCode"
    }
    input_template = "\"neon1 AWS account: <what> (<source>) at <when> in <region>. By <kind> <who> from <from>. Error, if it was refused: <failed>. If this wasn't you, follow the incident response plan: disable the key or session first, delete nothing.\""
  }
}
