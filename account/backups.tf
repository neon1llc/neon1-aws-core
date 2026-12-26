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
