# account/backup/main.tf - A daily AWS Backup of the named tables and buckets, copied to a second vault
# when one is given. Point-in-time recovery stays on; this adds a copy that outlives the table or bucket.


# Inputs: what to back up, where to copy it, and how long to keep it
variable "name" {
  description = "Name for the vault, plan, selection, and role."
  type        = string
}

variable "resources" {
  description = "ARNs of the tables and buckets to back up. Buckets need versioning."
  type        = list(string)
}

variable "copy_vault_arn" {
  description = "Vault in the second account to copy each backup to. Empty keeps one copy, here."
  type        = string
  default     = ""
}

variable "keep_days" {
  description = "Days each backup and each copy is kept."
  type        = number
  default     = 35
}

module "vault" {
  source          = "./vault"
  name            = var.name
  copy_to_account = var.copy_vault_arn == "" ? "" : split(":", var.copy_vault_arn)[4]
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
    target_vault_name            = module.vault.name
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

output "vault_name" {
  description = "The source vault."
  value       = module.vault.name
}

output "role_arn" {
  description = "The role backup and copy jobs run as."
  value       = aws_iam_role.backup.arn
}
