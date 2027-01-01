# github/app_boundaries.tf - Permission ceilings for bright's, notify's, and neon1-verify's functions, on dev and in production.
#
# Whatever a function role's own policy says, it can do no more than this. The deploy roles (apps.tf) may write a function
# role only while its ceiling is attached. Each list is what the functions use today; a function that needs more needs it
# here first, applied by hand.


# --- bright: its API, which also runs the nightly and weekly jobs ---

data "aws_iam_policy_document" "boundary_bright" {
  for_each = local.app_envs

  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/bright-${each.key}-*"]
  }

  # Rows in its own table; no table management
  statement {
    sid       = "Table"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:BatchWriteItem", "dynamodb:Query"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/bright-${each.key}", "arn:aws:dynamodb:us-east-1:${local.account}:table/bright-${each.key}/index/*"]
  }

  # Who may not sign up, and the AI credit ledger every portal shares: entries are added, never changed or removed
  statement {
    sid     = "SharedTables"
    actions = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:Query"]
    resources = [
      "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-signup-guard-${each.key}",
      "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-credits-${each.key}",
      "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-credits-${each.key}/index/*",
    ]
  }

  # What learners and tutors upload. The tag is the malware scan's verdict, so the API may read it and never write it
  statement {
    sid       = "Materials"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:GetObjectTagging"]
    resources = ["arn:aws:s3:::bright-${each.key}-materials-${local.account}/*"]
  }
  statement {
    sid       = "MaterialsList"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::bright-${each.key}-materials-${local.account}"]
  }

  # Its own secrets, read when it starts
  statement {
    sid       = "OwnSecrets"
    actions   = ["ssm:GetParameters"]
    resources = [for name in ["origin_secret", "doc_token_secret", "signing_key", "livekit_url", "livekit_api_key", "livekit_api_secret", "request_signs"] : "arn:aws:ssm:us-east-1:${local.account}:parameter/bright/${each.key}/${name}"]
  }

  # Stripe: bright's own keys in production, 1NEON's test keys on dev
  statement {
    sid     = "StripeKeys"
    actions = ["ssm:GetParameter"]
    resources = [for name in {
      dev  = ["/1neon/dev/stripe/secret-key", "/1neon/dev/stripe/bright-webhook-secret"]
      prod = ["/bright/prod/stripe/secret-key", "/bright/prod/stripe/webhook-secret"]
    }[each.key] : "arn:aws:ssm:us-east-1:${local.account}:parameter${name}"]
  }
  statement {
    sid       = "SecretsKey"
    actions   = ["kms:Decrypt"]
    resources = ["arn:aws:kms:us-east-1:${local.account}:key/*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.us-east-1.amazonaws.com"]
    }
  }

  # 1NEON's user pool in the same environment: look someone up, invite them, and add them to bright's group
  statement {
    sid       = "Directory"
    actions   = ["cognito-idp:AdminGetUser", "cognito-idp:AdminCreateUser", "cognito-idp:AdminAddUserToGroup"]
    resources = data.aws_cognito_user_pools.portal[each.key].arns
  }

  # When someone erases their bright account, 1NEON decides whether the shared sign-in ends too, in a function that does only that
  statement {
    sid       = "Portal"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:1neon-${each.key}-erased"]
  }

  # Mail from the notify subdomain; the neon1.tech identities are here only as recipients
  statement {
    sid     = "Mail"
    actions = ["ses:SendEmail"]
    resources = [
      "arn:aws:ses:us-east-1:${local.account}:identity/notify.neon1.tech",
      "arn:aws:ses:us-east-1:${local.account}:identity/neon1.tech",
      "arn:aws:ses:us-east-1:${local.account}:identity/*@neon1.tech",
      "arn:aws:ses:us-east-1:${local.account}:configuration-set/1neon-${each.key}",
    ]
    condition {
      test     = "StringLike"
      variable = "ses:FromAddress"
      values   = ["*@notify.neon1.tech"]
    }
    # Development sends from production's domain, so its name on every message must say so
    dynamic "condition" {
      for_each = each.key == "dev" ? [1] : []
      content {
        test     = "StringLike"
        variable = "ses:FromDisplayName"
        values   = ["[DEV] *"]
      }
    }
  }

  # The drafting model and its fallback, where the stack turns AI on
  statement {
    sid     = "Drafting"
    actions = ["bedrock:InvokeModel"]
    resources = flatten([for model in var.bright_model_ids : [
      "arn:aws:bedrock:us-east-1:${local.account}:inference-profile/us.${model}",
      "arn:aws:bedrock:*::foundation-model/${model}",
    ]])
  }
}

resource "aws_iam_policy" "boundary_bright" {
  for_each    = local.app_envs
  name        = "neon1-boundary-bright-${each.key}"
  description = "Ceiling for bright ${each.key} function roles"
  policy      = data.aws_iam_policy_document.boundary_bright[each.key].json
}


# --- bright: the role GuardDuty takes to scan uploads and tag each with its verdict ---

data "aws_iam_policy_document" "boundary_bright_scan" {
  for_each = local.app_envs

  # The event rule GuardDuty makes and manages for itself
  statement {
    sid       = "OwnRule"
    actions   = ["events:PutRule", "events:DeleteRule", "events:PutTargets", "events:RemoveTargets"]
    resources = ["arn:aws:events:us-east-1:${local.account}:rule/DO-NOT-DELETE-AmazonGuardDutyMalwareProtectionS3*"]
    condition {
      test     = "StringLike"
      variable = "events:ManagedBy"
      values   = ["malware-protection-plan.guardduty.amazonaws.com"]
    }
  }
  statement {
    sid       = "OwnRuleRead"
    actions   = ["events:DescribeRule", "events:ListTargetsByRule"]
    resources = ["arn:aws:events:us-east-1:${local.account}:rule/DO-NOT-DELETE-AmazonGuardDutyMalwareProtectionS3*"]
  }

  statement {
    sid       = "Bucket"
    actions   = ["s3:PutBucketNotification", "s3:GetBucketNotification", "s3:ListBucket"]
    resources = ["arn:aws:s3:::bright-${each.key}-materials-${local.account}"]
  }
  statement {
    sid       = "Files"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:GetObjectTagging", "s3:GetObjectVersionTagging", "s3:PutObjectTagging", "s3:PutObjectVersionTagging"]
    resources = ["arn:aws:s3:::bright-${each.key}-materials-${local.account}/h_*"]
  }
  statement {
    sid       = "OwnTest"
    actions   = ["s3:PutObject"]
    resources = ["arn:aws:s3:::bright-${each.key}-materials-${local.account}/malware-protection-resource-validation-object"]
  }
}

resource "aws_iam_policy" "boundary_bright_scan" {
  for_each    = local.app_envs
  name        = "neon1-boundary-bright-scan-${each.key}"
  description = "Ceiling for the role that scans bright ${each.key} uploads"
  policy      = data.aws_iam_policy_document.boundary_bright_scan[each.key].json
}


# --- notify: the notice function and the one that takes emailed replies ---

data "aws_iam_policy_document" "boundary_notify" {
  for_each = local.app_envs

  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [for name in ["neon1-notify-${each.key}", "neon1-notify-${each.key}-inbound"] : "arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/${name}:*"]
  }

  statement {
    sid       = "Table"
    actions   = ["dynamodb:PutItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-notify-${each.key}"]
  }

  # An emailed reply, read once
  statement {
    sid       = "Replies"
    actions   = ["s3:GetObject"]
    resources = ["arn:aws:s3:::neon1-notify-inbound-${each.key}-${local.account}/reply/*"]
  }

  statement {
    sid       = "Secrets"
    actions   = ["ssm:GetParameters"]
    resources = [for name in ["pushover_app_token", "pushover_user_key", "reply_secret", "sms_to"] : "arn:aws:ssm:us-east-1:${local.account}:parameter/neon1-notify/${each.key}/${name}"]
  }
  statement {
    sid       = "SecretsKey"
    actions   = ["kms:Decrypt"]
    resources = ["arn:aws:kms:us-east-1:${local.account}:key/*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.us-east-1.amazonaws.com"]
    }
  }

  # Mail from the notify subdomain; the neon1.tech identities are here only as recipients
  statement {
    sid     = "Mail"
    actions = ["ses:SendEmail", "ses:SendRawEmail"]
    resources = [
      "arn:aws:ses:us-east-1:${local.account}:identity/notify.neon1.tech",
      "arn:aws:ses:us-east-1:${local.account}:identity/neon1.tech",
      "arn:aws:ses:us-east-1:${local.account}:identity/*@neon1.tech",
      "arn:aws:ses:us-east-1:${local.account}:configuration-set/neon1-notify-${each.key}",
    ]
    condition {
      test     = "StringLike"
      variable = "ses:FromAddress"
      values   = ["*@notify.neon1.tech"]
    }
    # Development sends from production's domain, so its name on every message must say so
    dynamic "condition" {
      for_each = each.key == "dev" ? [1] : []
      content {
        test     = "StringLike"
        variable = "ses:FromDisplayName"
        values   = ["[DEV] *"]
      }
    }
  }

  # An accepted reply goes to 1NEON's API in the same environment, and a held one to the notice function
  statement {
    sid       = "Pass"
    actions   = ["lambda:InvokeFunction"]
    resources = [for name in ["1neon-${each.key}-api", "neon1-notify-${each.key}"] : "arn:aws:lambda:us-east-1:${local.account}:function:${name}"]
  }
  statement {
    sid       = "Failed"
    actions   = ["sqs:SendMessage"]
    resources = ["arn:aws:sqs:us-east-1:${local.account}:neon1-notify-${each.key}-inbound-failed"]
  }
}

resource "aws_iam_policy" "boundary_notify" {
  for_each    = local.app_envs
  name        = "neon1-boundary-notify-${each.key}"
  description = "Ceiling for neon1-notify ${each.key} function roles"
  policy      = data.aws_iam_policy_document.boundary_notify[each.key].json
}


# --- neon1-verify: the check itself and its daily list refresh, which share one role ---

data "aws_iam_policy_document" "boundary_verify" {
  for_each = local.app_envs

  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/neon1-verify-${each.key}:*"]
  }

  statement {
    sid       = "Table"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Query"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-verify-${each.key}"]
  }

  statement {
    sid       = "Secret"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:us-east-1:${local.account}:parameter/neon1-verify/${each.key}/key"]
  }
  statement {
    sid       = "SecretKey"
    actions   = ["kms:Decrypt"]
    resources = ["arn:aws:kms:us-east-1:${local.account}:key/*"]
    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.us-east-1.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "boundary_verify" {
  for_each    = local.app_envs
  name        = "neon1-boundary-verify-${each.key}"
  description = "Ceiling for neon1-verify ${each.key} function role"
  policy      = data.aws_iam_policy_document.boundary_verify[each.key].json
}
