# account/backups.tf - Daily backups of neon1's production data and of Terraform's state, in a vault that refuses
# early deletion, each copied to the backup account (made by backup-account/, which applies first).


data "aws_organizations_organization" "this" {}

locals {
  backup_account = one([for a in data.aws_organizations_organization.this.accounts : a.id if a.name == "neon1-backup"])

  backed_up = [
    "arn:aws:dynamodb:us-east-1:${local.account}:table/1neon-prod",
    "arn:aws:s3:::neon1-1neon-docs-prod",
    "arn:aws:s3:::neon1-1neon-records-prod",
    # Its records only: bright's file bucket has no versions, which AWS Backup needs, so an erased file really goes
    "arn:aws:dynamodb:us-east-1:${local.account}:table/bright-prod",
  ]

  backed_up_more = [
    # Admin, the sign-up guard it shares with 1NEON and bright, and Amplify. Notify and verify hold only what expires or is fetched again
    "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-admin-prod-auth",
    "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-admin-prod-snapshots",
    "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-signup-guard-prod",
    "arn:aws:dynamodb:us-east-1:${local.account}:table/neon1-amplify-prod",
    # State holds secrets, so who may restore a copy matters as much as who may read the bucket. Named through the
    # versioning, which is then on before the first backup
    "arn:aws:s3:::${aws_s3_bucket_versioning.tfstate.bucket}",
  ]
}


# The vault, the daily plan, and the role that runs it (backup/)
module "backup" {
  source = "./backup"
  name   = "neon1-backup"

  copy_vault_arn = "arn:aws:backup:us-east-1:${local.backup_account}:backup-vault:neon1-backup-copies"

  resources      = local.backed_up
  more_resources = local.backed_up_more
}


# The backup account may send a copy back in, to be restored here, and nothing else
resource "aws_backup_vault_policy" "backup" {
  backup_vault_name = module.backup.vault_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${local.backup_account}:root" }
      Action    = "backup:CopyIntoBackupVault"
      Resource  = "*"
    }]
  })
}


# A backup or copy that doesn't finish is emailed by the uptime function (uptime.tf). AWS service events and
# these few invocations cost nothing
resource "aws_cloudwatch_event_rule" "backup_failed" {
  name        = "neon1-backup-failed"
  description = "AWS Backup jobs that failed, stopped, or never started, and copies that failed"

  event_pattern = jsonencode({
    source = ["aws.backup"]
    "$or" = [
      { "detail-type" = ["Backup Job State Change"], detail = { state = ["FAILED", "ABORTED", "EXPIRED"] } },
      { "detail-type" = ["Copy Job State Change"], detail = { state = ["FAILED"] } },
    ]
  })
}

resource "aws_cloudwatch_event_target" "backup_failed" {
  rule = aws_cloudwatch_event_rule.backup_failed.name
  arn  = aws_lambda_function.uptime_alert.arn
}

resource "aws_lambda_permission" "backup_failed" {
  statement_id  = "AllowBackupFailedRule"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.uptime_alert.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.backup_failed.arn
}


# A plan or selection that is gone starts no job, so nothing fails and the rule above stays quiet. The daily run finishes by
# 7 AM Eastern, so 30 hours with none finished means a day was missed. CloudWatch looks back a little further than that when
# hours are empty, so the notice can come some hours later
resource "aws_cloudwatch_metric_alarm" "backup_missing" {
  alarm_name          = "neon1-backup-missing"
  alarm_description   = "No backup has finished in the vault neon1-backup for more than a day. Check that its plan and selection are still there."
  namespace           = "AWS/Backup"
  metric_name         = "NumberOfBackupJobsCompleted"
  dimensions          = { BackupVaultName = "neon1-backup" }
  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 30
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.uptime.arn]
  ok_actions          = [aws_sns_topic.uptime.arn]
}
