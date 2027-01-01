# account/security-alerts.tf - Emails the owner about the few account events that are never routine: root in use,
# new ways in, and anything that weakens the audit trail, the backups, or these alerts. It lives in the
# account stack and emails directly, so it depends on no app. The admin portal keeps its own, wider set for display.

locals {
  security_alerts = "neon1-account-security"
  # Names are matched from their start: EventBridge refuses a rule with several patterns that begin with a star
  policy_start = "arn:aws:iam::${local.account}:policy/"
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
    # A new role everyone may use. Apart from the keeper rule's other two trusts, which with this one are too complex for one rule
    anyone = {
      "detail-type" = ["AWS API Call via CloudTrail"]
      source        = ["aws.iam"]
      detail        = { eventName = ["CreateRole"], requestParameters = { assumeRolePolicyDocument = [{ wildcard = local.everyone_trust }] } }
    }
    # A new role that machines outside AWS may use, through the two services that hand one out. Apart for the same reason
    machines = {
      "detail-type" = ["AWS API Call via CloudTrail"]
      source        = ["aws.iam"]
      detail        = { eventName = ["CreateRole"], requestParameters = { assumeRolePolicyDocument = [for trust in local.machine_trusts : { wildcard = trust }] } }
    }
    # The record of what happened, the copies, and the stops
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
          detail        = { eventName = ["DisableKey", "ScheduleKeyDeletion", "PutKeyPolicy"] }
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
            requestParameters = { policyArn = [{ prefix = "${local.policy_start}neon1-boundary-" }, { wildcard = "${local.policy_start}neon1-*-boundary" }, { prefix = "${local.policy_start}neon1-dev-spend-stop" }, "${local.policy_start}neon1-bedrock-deny"] }
          }
        },
      ]
    }
    # These alerts themselves. Apart from the records, because one rule with both is over EventBridge's 2,048 characters
    alerts = {
      "$or" = [
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.events"]
          detail        = { eventName = ["DisableRule", "DeleteRule", "PutRule"], requestParameters = { name = [{ prefix = "${local.security_alerts}-" }] } }
        },
        # A rule's targets are changed by calls that name the rule as "rule", not "name". Every apply that changes one of
        # these rules emails too, which is the point
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.events"]
          detail        = { eventName = ["RemoveTargets", "PutTargets"], requestParameters = { rule = [{ prefix = "${local.security_alerts}-" }] } }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.sns"]
          detail        = { eventName = ["DeleteTopic", "SetTopicAttributes"], requestParameters = { topicArn = [{ suffix = ":${local.security_alerts}" }] } }
        },
        {
          "detail-type" = ["AWS API Call via CloudTrail"]
          source        = ["aws.sns"]
          detail        = { eventName = ["Unsubscribe", "SetSubscriptionAttributes"], requestParameters = { subscriptionArn = [{ prefix = "arn:aws:sns:us-east-1:${local.account}:${local.security_alerts}:" }] } }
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

# Only these rules may publish, the alarms on the two functions that send the other alerts, and neon1-notify's in production. The daily
# check (drift.tf) publishes by its own role's policy
resource "aws_sns_topic_policy" "security" {
  arn = aws_sns_topic.security.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "RulesPublish"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.security.arn
        Condition = { ArnLike = { "aws:SourceArn" = "arn:aws:events:us-east-1:${local.account}:rule/${local.security_alerts}-*" } }
      },
      {
        Sid       = "SenderAlarmsPublish"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = "sns:Publish"
        Resource  = aws_sns_topic.security.arn
        # neon1-notify delivers every other alert, so its production alarms come here too. Development's never do
        Condition = { ArnLike = { "aws:SourceArn" = [for name in ["neon1-*-alert-failing", "neon1-notify-prod-*"] : "arn:aws:cloudwatch:us-east-1:${local.account}:alarm:${name}"] } }
      },
    ]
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

# The uptime and cost alerts each pass through a function. If one fails, nobody would hear of it, so its alarm comes here,
# where no function stands between
resource "aws_cloudwatch_metric_alarm" "alert_sender" {
  for_each = {
    uptime = aws_lambda_function.uptime_alert.function_name
    cost   = aws_lambda_function.cost_alert.function_name
  }

  alarm_name          = "neon1-${each.key}-alert-failing"
  alarm_description   = "${each.value} failed, so an alert may not have been sent. Its log is /aws/lambda/${each.value}."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = each.value }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.security.arn]
}

# A rule that matched and could not hand its event to the topic would otherwise fail without a word. The alarm
# reaches the topic by CloudWatch's own route, not the rule's
resource "aws_cloudwatch_metric_alarm" "rule_undelivered" {
  for_each = merge(aws_cloudwatch_event_rule.security, { keeper = aws_cloudwatch_event_rule.keeper })

  alarm_name          = "neon1-security-${each.key}-alert-failing"
  alarm_description   = "The rule ${each.value.name} matched an account event and could not deliver it, so a security email was not sent. Look the event up in CloudTrail."
  namespace           = "AWS/Events"
  metric_name         = "FailedInvocations"
  dimensions          = { RuleName = each.value.name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.security.arn]
}
