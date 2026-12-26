# account/backup-destination/main.tf - The second account's side: one vault that only the main account
# can copy into. Apply with the second account's credentials, then give its ARN to the account stack as
# backup_copy_vault_arn.
# Usage: terraform -chdir=account/backup-destination apply -var source_account=<main account ID>


terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

variable "source_account" {
  description = "The account that copies its backups here."
  type        = string
}

module "vault" {
  source            = "../backup/vault"
  name              = "neon1-backup-copies"
  copy_from_account = var.source_account
}

output "arn" {
  description = "Give this to the account stack as backup_copy_vault_arn."
  value       = module.vault.arn
}
