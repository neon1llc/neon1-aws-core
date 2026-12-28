# account/backups.tf - Daily backups of 1NEON production's data, in a vault that refuses early deletion, each copied
# to the backup account (made by backup-account/, which applies first).


data "aws_organizations_organization" "this" {}

locals {
  backup_account = one([for a in data.aws_organizations_organization.this.accounts : a.id if a.name == "neon1-backup"])
}


module "backup" {
  source = "./backup"
  name   = "neon1-backup"

  copy_vault_arn = "arn:aws:backup:us-east-1:${local.backup_account}:backup-vault:neon1-backup-copies"

  resources = [
    "arn:aws:dynamodb:us-east-1:${local.account}:table/1neon-prod",
    "arn:aws:s3:::neon1-1neon-docs-prod",
    "arn:aws:s3:::neon1-1neon-records-prod",
  ]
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
