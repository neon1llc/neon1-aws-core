# account/backup/vault/main.tf - One AWS Backup vault and its key. Used for the daily backups here and,
# in the second account, for the copies.


terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}


# Inputs: the vault's name, and the other account when copies cross accounts
variable "name" {
  description = "Vault name, also used for the key's alias."
  type        = string
}

variable "copy_from_account" {
  description = "Account allowed to copy backups into this vault. Empty for none."
  type        = string
  default     = ""
}

variable "copy_to_account" {
  description = "Account this vault's backups are copied to, which needs to decrypt them. Empty for none."
  type        = string
  default     = ""
}

data "aws_caller_identity" "current" {}


# A customer managed key, because the AWS managed one can't be shared with another account
resource "aws_kms_key" "vault" {
  description             = "${var.name} backup vault"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [{
        Sid       = "AccountAdministers"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      }],
      var.copy_to_account == "" ? [] : [{
        Sid       = "DestinationReads"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.copy_to_account}:root" }
        Action    = ["kms:Decrypt", "kms:DescribeKey", "kms:CreateGrant"]
        Resource  = "*"
      }],
    )
  })
}

resource "aws_kms_alias" "vault" {
  name          = "alias/${var.name}"
  target_key_id = aws_kms_key.vault.key_id
}

resource "aws_backup_vault" "this" {
  name        = var.name
  kms_key_arn = aws_kms_key.vault.arn
}

# Lets the source account put copies here, and nothing else
resource "aws_backup_vault_policy" "copy_in" {
  count             = var.copy_from_account == "" ? 0 : 1
  backup_vault_name = aws_backup_vault.this.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${var.copy_from_account}:root" }
      Action    = "backup:CopyIntoBackupVault"
      Resource  = "*"
    }]
  })
}

output "arn" {
  description = "The vault's ARN."
  value       = aws_backup_vault.this.arn
}

output "name" {
  description = "The vault's name."
  value       = aws_backup_vault.this.name
}
