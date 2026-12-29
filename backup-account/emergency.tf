# backup-account/emergency.tf - A second way into the backup account, for when the main account can't be used: neon1's
# Google Workspace sign-in opens a role that can restore a copy and read what it restored. It can't delete a copy,
# change a permission, or make a user or key, and nothing about it is stored: AWS hands out one hour at a time.
# Every sign-in and every restore is emailed from this account, so the notice doesn't depend on the main one.
#
# Google's side is a custom SAML app: ACS URL https://signin.aws.amazon.com/saml, entity ID urn:amazon:webservices,
# name ID the primary email, and AWS's Role and RoleSessionName attributes. Its metadata (a public certificate and
# an address, no secret) is kept in Parameter Store, and its hash here: everyday roles can write a parameter, and
# whoever chooses the metadata chooses who may enter. An apply with either missing fails and never removes this way in.


# --- Who may enter ---


# Google's side of the sign-in, as downloaded from its admin console
data "aws_ssm_parameter" "google" {
  name = "/neon1/backup-account/google-saml-metadata"
}

# Trusts Google's sign-in, and only with the metadata that was reviewed
resource "aws_iam_saml_provider" "google" {
  provider               = aws.backup
  name                   = "google-workspace"
  saml_metadata_document = nonsensitive(data.aws_ssm_parameter.google.value)

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = sha256(nonsensitive(data.aws_ssm_parameter.google.value)) == var.google_metadata_sha256
      error_message = "Google's metadata in Parameter Store isn't the one reviewed. Compare it with a fresh download from the Google Admin console before changing google_metadata_sha256."
    }
  }

  depends_on = [aws_iam_role.entry]
}

# One person, by the address Google vouches for, so another Workspace user can't use it. A Workspace super admin could
# reset that person or change what Google sends, so it is only as safe as the Workspace's admins. Whether they passed
# a second step is Google's to enforce: AWS isn't told
resource "aws_iam_role" "emergency" {
  provider             = aws.backup
  name                 = "neon1-emergency"
  description          = "Restore a copy and read it, signed in with Google, when the main account can't be used"
  max_session_duration = 3600

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_saml_provider.google.arn }
      Action    = "sts:AssumeRoleWithSAML"
      Condition = {
        StringEquals = {
          "SAML:aud" = "https://signin.aws.amazon.com/saml"
          "SAML:sub" = var.emergency_email
        }
      }
    }]
  })

  lifecycle {
    prevent_destroy = true
  }
}


# --- What they may do ---


# Restore into names that start with neon1-restored-: this role can't read or delete a table or bucket named otherwise
resource "aws_iam_role_policy" "emergency" {
  provider = aws.backup
  name     = "restore-and-read"
  role     = aws_iam_role.emergency.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "SeeCopiesAndStartRestores"
        Effect   = "Allow"
        Action   = ["backup:Describe*", "backup:Get*", "backup:List*", "backup:StartRestoreJob"]
        Resource = "*"
      },
      {
        Sid       = "RestoreWithTheRestoreRole"
        Effect    = "Allow"
        Action    = "iam:PassRole"
        Resource  = aws_iam_role.restore.arn
        Condition = { StringEquals = { "iam:PassedToService" = "backup.amazonaws.com" } }
      },
      {
        Sid      = "FindThings"
        Effect   = "Allow"
        Action   = ["iam:ListRoles", "dynamodb:ListTables", "s3:ListAllMyBuckets", "s3:GetBucketLocation"]
        Resource = "*"
      },
      {
        Sid    = "ReadRestoredTables"
        Effect = "Allow"
        Action = [
          "dynamodb:DescribeTable", "dynamodb:GetItem", "dynamodb:BatchGetItem", "dynamodb:Query", "dynamodb:Scan",
          "dynamodb:DeleteTable",
        ]
        Resource = [local.restored_table, "${local.restored_table}/index/*"]
      },
      {
        # A restore needs a bucket to go into, made first with versioning on
        Sid    = "MakeAndReadRestoredBuckets"
        Effect = "Allow"
        Action = [
          "s3:CreateBucket", "s3:PutBucketVersioning", "s3:GetBucketVersioning", "s3:GetBucketPublicAccessBlock",
          "s3:GetEncryptionConfiguration", "s3:ListBucket", "s3:ListBucketVersions", "s3:GetObject", "s3:GetObjectVersion",
          "s3:GetObjectTagging", "s3:DeleteObject", "s3:DeleteObjectVersion", "s3:DeleteBucket",
        ]
        Resource = ["arn:aws:s3:::neon1-restored-*"]
      },
      {
        # A command line in the browser, with the session's own hour and no key to keep
        Sid    = "CommandLineInTheBrowser"
        Effect = "Allow"
        Action = [
          "cloudshell:CreateEnvironment", "cloudshell:CreateSession", "cloudshell:DescribeEnvironments",
          "cloudshell:GetEnvironmentStatus", "cloudshell:GetFileDownloadUrls", "cloudshell:PutCredentials",
          "cloudshell:StartEnvironment", "cloudshell:StopEnvironment",
        ]
        Resource = "*"
      },
    ]
  })
}

locals {
  restored_table = "arn:aws:dynamodb:us-east-1:${aws_organizations_account.backup.id}:table/neon1-restored-*"
  watch_trail    = "arn:aws:cloudtrail:us-east-1:${aws_organizations_account.backup.id}:trail/neon1-backup-trail"
}


# --- Telling someone ---


# EventBridge sees a sign-in only where a trail is on. The first trail is free; its files cost pennies
#trivy:ignore:AWS-0089
resource "aws_s3_bucket" "watch" {
  provider = aws.backup
  bucket   = "neon1-backup-trail-${aws_organizations_account.backup.id}"

  depends_on = [aws_iam_role.entry]
}

# The trail's files are never public
resource "aws_s3_bucket_public_access_block" "watch" {
  provider                = aws.backup
  bucket                  = aws_s3_bucket.watch.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

#trivy:ignore:AWS-0132
resource "aws_s3_bucket_server_side_encryption_configuration" "watch" {
  provider = aws.backup
  bucket   = aws_s3_bucket.watch.id

  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

# A file that is overwritten or deleted keeps its earlier version for 30 days
resource "aws_s3_bucket_versioning" "watch" {
  provider = aws.backup
  bucket   = aws_s3_bucket.watch.id
  versioning_configuration { status = "Enabled" }
}

# Files are kept just over a year
resource "aws_s3_bucket_lifecycle_configuration" "watch" {
  provider = aws.backup
  bucket   = aws_s3_bucket.watch.id

  rule {
    id     = "expire-after-400-days"
    status = "Enabled"
    filter {}

    expiration { days = 400 }
    noncurrent_version_expiration { noncurrent_days = 30 }
    abort_incomplete_multipart_upload { days_after_initiation = 7 }
  }

  depends_on = [aws_s3_bucket_versioning.watch]
}

# Only this account's trail writes here, and only over HTTPS
resource "aws_s3_bucket_policy" "watch" {
  provider = aws.backup
  bucket   = aws_s3_bucket.watch.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "CloudTrailAclCheck"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:GetBucketAcl"
        Resource  = aws_s3_bucket.watch.arn
        Condition = { StringEquals = { "aws:SourceArn" = local.watch_trail } }
      },
      {
        Sid       = "CloudTrailWrite"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.watch.arn}/AWSLogs/${aws_organizations_account.backup.id}/*"
        Condition = { StringEquals = { "aws:SourceArn" = local.watch_trail, "s3:x-amz-acl" = "bucket-owner-full-control" } }
      },
      {
        Sid       = "HttpsOnly"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.watch.arn, "${aws_s3_bucket.watch.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.watch]
}

#trivy:ignore:AWS-0015
resource "aws_cloudtrail" "watch" {
  provider                      = aws.backup
  name                          = "neon1-backup-trail"
  s3_bucket_name                = aws_s3_bucket.watch.id
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true

  depends_on = [aws_s3_bucket_policy.watch]
}

# A sign-in sent to another region's address isn't seen here, but a restore is, since the vault is in this region.
# So delete what was restored as soon as it has been used: until then it can be read without a restore
resource "aws_cloudwatch_event_rule" "entered" {
  provider    = aws.backup
  name        = "neon1-emergency-used"
  description = "Someone signed in through Google, or started restoring a copy"
  # CloudTrail counts this sign-in as a read, which a rule leaves out unless told otherwise
  state = "ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS"

  event_pattern = jsonencode({
    # The console sign-in is the one that names the address it came from; for the first, AWS names only itself
    detail-type = ["AWS API Call via CloudTrail", "AWS Console Sign In via CloudTrail"]
    detail      = { eventName = ["AssumeRoleWithSAML", "ConsoleLogin", "StartRestoreJob"] }
  })

  depends_on = [aws_iam_role.entry]
}

# Names and times only, no data, so the default encryption isn't worth a paid key
#trivy:ignore:AWS-0095
resource "aws_sns_topic" "entered" {
  provider = aws.backup
  name     = "neon1-emergency-used"

  depends_on = [aws_iam_role.entry]
}

# No condition on which rule: AWS has said EventBridge can't use one with SNS, and a lost notice is worse than a fake one
resource "aws_sns_topic_policy" "entered" {
  provider = aws.backup
  arn      = aws_sns_topic.entered.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.entered.arn
    }]
  })
}

# Each address must press the link in AWS's first email
resource "aws_sns_topic_subscription" "entered" {
  provider  = aws.backup
  for_each  = toset(var.alert_emails)
  topic_arn = aws_sns_topic.entered.arn
  protocol  = "email"
  endpoint  = each.value
}

# The email says what was done, when, from where, and by whom, then what to do if it wasn't expected
resource "aws_cloudwatch_event_target" "entered" {
  provider = aws.backup
  rule     = aws_cloudwatch_event_rule.entered.name
  arn      = aws_sns_topic.entered.arn

  input_transformer {
    input_paths = {
      what = "$.detail.eventName"
      when = "$.detail.eventTime"
      from = "$.detail.sourceIPAddress"
      who  = "$.detail.userIdentity.arn"
      name = "$.detail.userIdentity.userName"
    }
    input_template = "\"neon1's backup account: <what> at <when> from <from> (<who><name>). If this wasn't you or a planned test, change the Google Workspace password and sign out its sessions, then revoke the neon1-emergency role's sessions from the main account. One already open can last an hour more.\""
  }
}
