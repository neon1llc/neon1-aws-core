# account/backups.tf - Daily backups of 1NEON production's data, with a copy to a second account once
# that account exists.


# The second account's vault, made by account/backup-destination
variable "backup_copy_vault_arn" {
  description = "Vault in the second account that gets a copy of each backup. Empty until the account exists."
  type        = string
  default     = ""
}

module "backup" {
  source         = "./backup"
  name           = "neon1-backup"
  copy_vault_arn = var.backup_copy_vault_arn

  resources = [
    "arn:aws:dynamodb:us-east-1:${local.account}:table/1neon-prod",
    "arn:aws:s3:::neon1-1neon-docs-prod",
    "arn:aws:s3:::neon1-1neon-records-prod",
  ]
}
