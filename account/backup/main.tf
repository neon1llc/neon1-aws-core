# account/backup/main.tf - A daily AWS Backup of the named tables and buckets into a locked vault. Point-in-time
# recovery stays on; this adds a copy that outlives the table or bucket and can't be deleted early.


terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}


# Inputs: what to back up and how long to keep it
variable "name" {
  description = "Name for the vault, plan, selection, and role."
  type        = string
}

variable "resources" {
  description = "ARNs of the tables and buckets to back up. Buckets need versioning."
  type        = list(string)
}

variable "keep_days" {
  description = "Days each backup is kept, and the least it can be kept."
  type        = number
  default     = 35
}

variable "copy_vault_arn" {
  description = "Vault in the backup account that gets a copy of each backup. Empty keeps one copy, here."
  type        = string
  default     = ""
}


variable "more_resources" {
  description = "More ARNs, held apart: AWS can't change a selection, only replace it, so adding here never touches the first."
  type        = list(string)
  default     = []
}


# Encrypted with the AWS managed backup key, which nobody can delete
resource "aws_backup_vault" "this" {
  name = var.name
}

# Vault Lock in governance mode: no backup is deleted or shortened before keep_days unless an administrator
# removes the lock first. Never add changeable_for_days: that makes it compliance mode, which nobody can undo
resource "aws_backup_vault_lock_configuration" "this" {
  backup_vault_name  = aws_backup_vault.this.name
  min_retention_days = var.keep_days
}


# AWS Backup assumes this role; the four managed policies cover DynamoDB and S3, both ways
resource "aws_iam_role" "backup" {
  name = var.name

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "backup.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  for_each = toset([
    "service-role/AWSBackupServiceRolePolicyForBackup",
    "service-role/AWSBackupServiceRolePolicyForRestores",
    "AWSBackupServiceRolePolicyForS3Backup",
    "AWSBackupServiceRolePolicyForS3Restore",
  ])
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/${each.value}"
}


# 5 AM Eastern, after the day's writes
resource "aws_backup_plan" "daily" {
  name = var.name

  rule {
    rule_name                    = "daily"
    target_vault_name            = aws_backup_vault.this.name
    schedule                     = "cron(0 5 * * ? *)"
    schedule_expression_timezone = "America/New_York"

    lifecycle {
      delete_after = var.keep_days
    }

    dynamic "copy_action" {
      for_each = var.copy_vault_arn == "" ? [] : [var.copy_vault_arn]
      content {
        destination_vault_arn = copy_action.value
        lifecycle {
          delete_after = var.keep_days
        }
      }
    }
  }
}

resource "aws_backup_selection" "daily" {
  name         = var.name
  plan_id      = aws_backup_plan.daily.id
  iam_role_arn = aws_iam_role.backup.arn
  resources    = var.resources

  depends_on = [aws_iam_role_policy_attachment.backup]
}

# The stores added since, in a selection of their own
resource "aws_backup_selection" "more" {
  count        = length(var.more_resources) > 0 ? 1 : 0
  name         = "${var.name}-more"
  plan_id      = aws_backup_plan.daily.id
  iam_role_arn = aws_iam_role.backup.arn
  resources    = var.more_resources

  depends_on = [aws_iam_role_policy_attachment.backup]
}

output "vault_name" {
  description = "The vault."
  value       = aws_backup_vault.this.name
}

output "role_arn" {
  description = "The role backup jobs run as."
  value       = aws_iam_role.backup.arn
}
