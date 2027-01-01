# github/boundaries.tf - Permission ceilings for the roles that the 1NEON and neon1-chat Terraform
# roles create for their own functions. Those Terraform roles may create or change a function role
# only with its boundary attached, and may never remove it, so a compromised workflow can't write
# itself a role that reaches past its own app. The boundaries live here, where only a person applies.


# --- 1NEON: the API, the sign-up trigger, and the GuardDuty malware scanner ---

data "aws_iam_policy_document" "boundary_portal" {
  # Its own log groups
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/${local.portal_prefix}-*"]
  }

  # Item reads and writes on its table; no table management
  statement {
    sid       = "Table"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Query", "dynamodb:BatchGetItem", "dynamodb:ConditionCheckItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/${local.portal_prefix}*"]
  }

  # Its table's change stream, read only, for the locked copy of the audit trail
  statement {
    sid       = "Stream"
    actions   = ["dynamodb:DescribeStream", "dynamodb:GetRecords", "dynamodb:GetShardIterator", "dynamodb:ListStreams"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/${local.portal_prefix}/stream/*"]
  }

  # The shared AI credit ledger (one table per stage, neon1-credits-<stage>): reads, and appends of entries. It is shared with
  # Bright and admin, so one account has one balance; 1NEON's Neo and Trin charge it. No table management
  statement {
    sid       = "Credits"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:Query"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-credits-*", "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-credits-*/index/*"]
  }

  # Who may not sign up, shared with Bright and admin: read at sign-up, and review requests written
  statement {
    sid       = "SignupGuard"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:Query"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-signup-guard-prod"]
  }

  # Objects in its own (production) buckets, including the scanner's tags and versions; dev's buckets end in -dev
  statement {
    sid = "Objects"
    actions = [
      "s3:GetObject", "s3:GetObjectVersion", "s3:GetObjectAttributes", "s3:PutObject", "s3:DeleteObject",
      "s3:GetObjectTagging", "s3:GetObjectVersionTagging", "s3:PutObjectTagging", "s3:PutObjectVersionTagging",
      # Locked copies of signed and billing records carry their own retention date
      "s3:PutObjectRetention",
    ]
    resources = ["arn:aws:s3:::neon1-1neon-*-prod/*"]
  }

  # The scanner watches its bucket through notifications
  statement {
    sid       = "Buckets"
    actions   = ["s3:ListBucket", "s3:GetBucketNotification", "s3:PutBucketNotification"]
    resources = ["arn:aws:s3:::neon1-1neon-*-prod"]
  }

  # Stripe's keys, read once per cold start from SecureString parameters under /1neon/prod/ (dev's are its own)
  statement {
    sid     = "Secrets"
    actions = ["ssm:GetParameters"]
    resources = [
      "arn:aws:ssm:us-east-1:${local.account}:parameter/1neon/prod/*",
      # neon1-notify's reply secret, which signs the Reply-To on project messages
      "arn:aws:ssm:us-east-1:${local.account}:parameter/neon1-notify/prod/reply_secret",
    ]
  }

  # Decrypting those parameters, only as SSM does on the function's behalf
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

  # Invites and account switches in 1NEON's user pool only
  statement {
    sid       = "Directory"
    actions   = ["cognito-idp:AdminGetUser", "cognito-idp:AdminCreateUser", "cognito-idp:AdminDisableUser", "cognito-idp:AdminEnableUser", "cognito-idp:AdminUserGlobalSignOut", "cognito-idp:AdminSetUserMFAPreference", "cognito-idp:AdminDeleteUser", "cognito-idp:AdminListGroupsForUser", "cognito-idp:AdminRemoveUserFromGroup", "cognito-idp:ListUsers"]
    resources = ["arn:aws:cognito-idp:us-east-1:${local.account}:userpool/${var.portal_user_pool_id}"]
  }

  # The API hands longer work to its own worker, this one function only
  statement {
    sid       = "Worker"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:${local.portal_prefix}-worker"]
  }

  # neon1's own alerts go through the neon1-notify function; this one function only
  statement {
    sid       = "Notify"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:neon1-notify-prod"]
  }

  # The human check on neon1.tech's forms, and the pass a sign-in gives a browser (neon1-verify)
  statement {
    sid       = "Verify"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:neon1-verify-prod"]
  }

  # After "This wasn't me": the function that cleans the account at Cognito (its own ceiling is below), and bright's
  # API function, which ends the account's sign-ins there
  statement {
    sid       = "AfterReport"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:${local.portal_prefix}-after-report", "arn:aws:lambda:us-east-1:${local.account}:function:bright-prod-api"]
  }

  # Mail from notify.neon1.tech only. SES also checks a recipient's identity when it's verified here,
  # so mail to @neon1.tech (the operators) needs neon1.tech and its address identities as well
  statement {
    sid       = "Mail"
    actions   = ["ses:SendEmail", "ses:SendRawEmail"]
    resources = ["arn:aws:ses:us-east-1:${local.account}:identity/notify.neon1.tech", "arn:aws:ses:us-east-1:${local.account}:identity/neon1.tech", "arn:aws:ses:us-east-1:${local.account}:identity/*@neon1.tech", "arn:aws:ses:us-east-1:${local.account}:configuration-set/${local.portal_prefix}"]
  }

  # Texts from the account's numbers (only 1NEON has any)
  statement {
    sid       = "Texts"
    actions   = ["sms-voice:SendTextMessage"]
    resources = ["arn:aws:sms-voice:us-east-1:${local.account}:phone-number/*"]
  }

  # The EventBridge rules GuardDuty manages for the scan
  statement {
    sid       = "ScanRules"
    actions   = ["events:PutRule", "events:DeleteRule", "events:PutTargets", "events:RemoveTargets", "events:DescribeRule"]
    resources = ["arn:aws:events:us-east-1:${local.account}:rule/DO-NOT-DELETE-AmazonGuardDutyMalwareProtectionS3*"]
  }

  # Neo for signed-in people: model calls only, to the one model 1NEON is set up with (through its US
  # cross-region profile). Switching models is a deliberate change to portal_neo_model_id
  statement {
    sid       = "Model"
    actions   = ["bedrock:InvokeModel"]
    resources = ["arn:aws:bedrock:us-east-1:${local.account}:inference-profile/us.${var.portal_neo_model_id}", "arn:aws:bedrock:us-*::foundation-model/${var.portal_neo_model_id}"]
  }

  # Trin, the project assistant: its answering model (through its US profile) and the embedding model it
  # searches an organization's own work with (Qwen3 Next 80B and Titan Text Embeddings V2 by default); switching is a change here
  statement {
    sid       = "Trin"
    actions   = ["bedrock:InvokeModel"]
    resources = ["arn:aws:bedrock:us-east-1:${local.account}:inference-profile/us.${var.portal_trin_model_id}", "arn:aws:bedrock:us-*::foundation-model/${var.portal_trin_model_id}", "arn:aws:bedrock:us-east-1::foundation-model/${var.portal_trin_embed_id}"]
  }
}

resource "aws_iam_policy" "boundary_portal" {
  name        = "neon1-boundary-1neon"
  description = "Ceiling for 1NEON function and scanner roles"
  policy      = data.aws_iam_policy_document.boundary_portal.json
}


# --- 1NEON's after-report function: it alone may set a password and sign in as an account, to take what an intruder added ---

data "aws_iam_policy_document" "boundary_portal_after_report" {
  for_each = { prod = local.portal_prefix, dev = local.portal_dev }

  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/${each.value}-after-report*"]
  }

  # Production's pool by its ID; dev's by its tag, as in dev.tf
  statement {
    sid       = "Account"
    actions   = ["cognito-idp:AdminSetUserPassword", "cognito-idp:AdminInitiateAuth", "cognito-idp:AdminUserGlobalSignOut", "cognito-idp:AdminSetUserMFAPreference"]
    resources = ["arn:aws:cognito-idp:us-east-1:${local.account}:userpool/${each.key == "prod" ? var.portal_user_pool_id : "*"}"]
    dynamic "condition" {
      for_each = each.key == "dev" ? ["dev"] : []
      content {
        test     = "StringEquals"
        variable = "aws:ResourceTag/Environment"
        values   = [condition.value]
      }
    }
  }
}

resource "aws_iam_policy" "boundary_portal_after_report" {
  for_each    = data.aws_iam_policy_document.boundary_portal_after_report
  name        = each.key == "prod" ? "neon1-boundary-1neon-after-report" : "neon1-boundary-1neon-dev-after-report"
  description = "Ceiling for 1NEON's after-report function role (${each.key})"
  policy      = each.value.json
}


# --- neon1-chat: one function that calls one model family and counts in one table ---

data "aws_iam_policy_document" "boundary_chat" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/${local.chat_prefix}*", "arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/neon1-chat-dev*"]
  }

  # Model calls only, to the one model the assistant is set up with (directly or through its US
  # cross-region profile). Switching models is a deliberate change to chat_model_id
  statement {
    sid       = "Model"
    actions   = ["bedrock:InvokeModel"]
    resources = ["arn:aws:bedrock:us-east-1:${local.account}:inference-profile/us.${var.chat_model_id}", "arn:aws:bedrock:us-*::foundation-model/${var.chat_model_id}"]
  }

  statement {
    sid       = "Counters"
    actions   = ["dynamodb:UpdateItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/${local.chat_prefix}", "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-chat-dev"]
  }

  # One setting of its own, and none of the others
  statement {
    sid       = "RequestSigns"
    actions   = ["ssm:GetParameter"]
    resources = [for env in ["prod", "dev"] : "arn:aws:ssm:us-east-1:${local.account}:parameter/neon1-chat/${env}/request_signs"]
  }

  # Neo's human check (neon1-verify), this one function only. Dev's ceiling replaces this statement with its own
  statement {
    sid       = "Verify"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:neon1-verify-prod"]
  }
}

resource "aws_iam_policy" "boundary_chat" {
  name        = "neon1-boundary-chat"
  description = "Ceiling for the neon1-chat function role"
  policy      = data.aws_iam_policy_document.boundary_chat.json
}

# Dev Neo's own ceiling: its own logs and counter table, the same model, the human check, and the credit ledger
data "aws_iam_policy_document" "boundary_chat_dev" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/neon1-chat-dev*"]
  }

  statement {
    sid       = "Model"
    actions   = ["bedrock:InvokeModel"]
    resources = ["arn:aws:bedrock:us-east-1:${local.account}:inference-profile/us.${var.chat_model_id}", "arn:aws:bedrock:us-*::foundation-model/${var.chat_model_id}"]
  }

  statement {
    sid       = "Counters"
    actions   = ["dynamodb:UpdateItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-chat-dev"]
  }

  # One setting of its own, and none of the others
  statement {
    sid       = "RequestSigns"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:us-east-1:${local.account}:parameter/neon1-chat/dev/request_signs"]
  }

  # Neo's human check (neon1-verify), this one function only
  statement {
    sid       = "Verify"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:neon1-verify-dev"]
  }

  # Neo's own use, one line per answer appended to dev's credit ledger. It can't read the ledger
  statement {
    sid       = "Ledger"
    actions   = ["dynamodb:PutItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-credits-dev"]
  }
}

resource "aws_iam_policy" "boundary_chat_dev" {
  name        = "neon1-boundary-chat-dev"
  description = "Ceiling for the dev neon1-chat function role"
  policy      = data.aws_iam_policy_document.boundary_chat_dev.json
}


# Set as the permissions_boundary on those roles in each repository
output "portal_boundary_arn" {
  description = "Permission ceiling for 1NEON's roles"
  value       = aws_iam_policy.boundary_portal.arn
}

output "chat_boundary_arn" {
  description = "Permission ceiling for the chat's roles"
  value       = aws_iam_policy.boundary_chat.arn
}


# --- Amplify dev: owner growth API, daily draft job, and raw-event expiry ---

data "aws_iam_policy_document" "boundary_amplify_dev" {
  # Its own log groups
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/neon1-amplify-dev-*"]
  }

  # Item reads and writes on its table and indexes; no table management
  statement {
    sid       = "Table"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Query", "dynamodb:BatchGetItem", "dynamodb:BatchWriteItem", "dynamodb:TransactWriteItems", "dynamodb:ConditionCheckItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-amplify-dev", "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-amplify-dev/index/*"]
  }

  # Its own parameters only
  statement {
    sid       = "Secrets"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = [for name in ["origin-secret", "device-key", "request_signs"] : "arn:aws:ssm:us-east-1:${local.account}:parameter/neon1-amplify/dev/${name}"]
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

  # The visit analysis pipeline: its downloaded public lists, and starting and running its own state machine
  # The dev site's own access logs, read for security; no other distribution's
  statement {
    sid       = "DevAccessLogs"
    actions   = ["s3:GetObject"]
    resources = ["arn:aws:s3:::neon1-access-logs-${local.account}/AWSLogs/${local.account}/CloudFront/site-dev/*"]
  }

  statement {
    sid       = "DevAccessLogList"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::neon1-access-logs-${local.account}"]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["AWSLogs/${local.account}/CloudFront/site-dev/*"]
    }
  }

  # Evidence kept for one incident
  statement {
    sid       = "Evidence"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["arn:aws:s3:::neon1-amplify-dev-evidence-${local.account}/*"]
  }

  statement {
    sid       = "Lists"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["arn:aws:s3:::neon1-amplify-dev-lists-${local.account}/lists/*"]
  }

  statement {
    sid       = "Pipeline"
    actions   = ["states:StartExecution", "lambda:InvokeFunction"]
    resources = ["arn:aws:states:us-east-1:${local.account}:stateMachine:neon1-amplify-dev-*", "arn:aws:lambda:us-east-1:${local.account}:function:neon1-amplify-dev-*"]
  }

  # A summary rebuild that keeps failing waits in its own queue
  statement {
    sid       = "RebuildQueue"
    actions   = ["sqs:SendMessage"]
    resources = ["arn:aws:sqs:us-east-1:${local.account}:neon1-amplify-dev-insights-rebuild-dlq"]
  }

  # The human check: the API asks it to remember a browser after an emailed code
  statement {
    sid       = "HumanCheck"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:neon1-verify-dev"]
  }

  # Admin's gate: whether an owner request came from the signed-in browser, with admin unlocked
  statement {
    sid       = "AdminGate"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:neon1-admin-dev-gate"]
  }

  # The connect code, from the one address every neon1 code comes from
  statement {
    sid       = "ConnectCodeMail"
    actions   = ["ses:SendEmail"]
    resources = ["arn:aws:ses:us-east-1:${local.account}:identity/*", "arn:aws:ses:us-east-1:${local.account}:configuration-set/1neon-dev"]
    condition {
      test     = "StringEquals"
      variable = "ses:FromAddress"
      values   = ["security@notify.neon1.tech"]
    }
    # Development sends from production's domain, so its name on every message must say so
    condition {
      test     = "StringLike"
      variable = "ses:FromDisplayName"
      values   = ["[DEV] *"]
    }
  }
}

# No SMS or model actions, and no mail but the connect code: Amplify drafts outreach but cannot deliver it.
resource "aws_iam_policy" "boundary_amplify_dev" {
  name        = "neon1-boundary-amplify-dev"
  description = "Ceiling for Amplify dev function roles"
  policy      = data.aws_iam_policy_document.boundary_amplify_dev.json
}


# --- Amplify prod: owner growth API, daily draft job, and raw-event expiry ---

data "aws_iam_policy_document" "boundary_amplify_prod" {
  # Where a failed rebuild of the insights waits
  statement {
    sid       = "RebuildQueue"
    actions   = ["sqs:SendMessage"]
    resources = ["arn:aws:sqs:us-east-1:${local.account}:neon1-amplify-prod-insights-rebuild-dlq"]
  }

  # Its own log groups
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/neon1-amplify-prod-*"]
  }

  # Item reads and writes on its table and indexes; no table management
  statement {
    sid       = "Table"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Query", "dynamodb:BatchGetItem", "dynamodb:BatchWriteItem", "dynamodb:TransactWriteItems", "dynamodb:ConditionCheckItem"]
    resources = ["arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-amplify-prod", "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-amplify-prod/index/*"]
  }

  # Its own parameters only
  statement {
    sid       = "Secrets"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = ["arn:aws:ssm:us-east-1:${local.account}:parameter/neon1-amplify/prod/*"]
  }

  # Asks admin whether an owner request passes its browser check, lock, and passkey tap
  statement {
    sid       = "AdminGate"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:neon1-admin-prod-gate"]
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

  # The human check: the API asks it about an address before mailing a code, and to remember a browser after one
  statement {
    sid       = "HumanCheck"
    actions   = ["lambda:InvokeFunction"]
    resources = ["arn:aws:lambda:us-east-1:${local.account}:function:neon1-verify-prod"]
  }

  # The connect code, from the one address every neon1 code comes from
  statement {
    sid       = "ConnectCodeMail"
    actions   = ["ses:SendEmail"]
    resources = ["arn:aws:ses:us-east-1:${local.account}:identity/*", "arn:aws:ses:us-east-1:${local.account}:configuration-set/1neon-prod"]
    condition {
      test     = "StringEquals"
      variable = "ses:FromAddress"
      values   = ["security@notify.neon1.tech"]
    }
  }

  # neon1.tech's own access logs, read for security; no other distribution's
  statement {
    sid       = "AccessLogs"
    actions   = ["s3:GetObject"]
    resources = ["arn:aws:s3:::neon1-access-logs-${local.account}/AWSLogs/${local.account}/CloudFront/site/*"]
  }

  statement {
    sid       = "AccessLogList"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::neon1-access-logs-${local.account}"]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["AWSLogs/${local.account}/CloudFront/site/*"]
    }
  }

  # Evidence kept for one incident
  statement {
    sid       = "Evidence"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["arn:aws:s3:::neon1-amplify-prod-evidence-${local.account}/*"]
  }

  # The visit analysis pipeline: its downloaded public lists, and starting and running its own state machine
  statement {
    sid       = "Lists"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["arn:aws:s3:::neon1-amplify-prod-lists-${local.account}/lists/*"]
  }

  statement {
    sid       = "Pipeline"
    actions   = ["states:StartExecution", "lambda:InvokeFunction"]
    resources = ["arn:aws:states:us-east-1:${local.account}:stateMachine:neon1-amplify-prod-*", "arn:aws:lambda:us-east-1:${local.account}:function:neon1-amplify-prod-*"]
  }
}

# No SMS or model actions, and no mail but the connect code: Amplify drafts outreach but cannot deliver it.
resource "aws_iam_policy" "boundary_amplify_prod" {
  name        = "neon1-boundary-amplify-prod"
  description = "Ceiling for Amplify prod function roles"
  policy      = data.aws_iam_policy_document.boundary_amplify_prod.json
}
