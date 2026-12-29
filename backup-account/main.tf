# backup-account/main.tf - A second AWS account that holds only copies of production's backups. It's a member of
# neon1's organization, billed with it, and fenced so that neither everyday roles, CI, nor the account itself
# can delete a copy early.
# Usage: make plan STACK=backup-account


# --- The organization ---


# Taken over to turn service control policies on; the services listed are the ones already trusted
import {
  to = aws_organizations_organization.this
  id = var.organization_id
}

resource "aws_organizations_organization" "this" {
  feature_set          = "ALL"
  enabled_policy_types = ["SERVICE_CONTROL_POLICY"]

  aws_service_access_principals = [
    "cloudtrail.amazonaws.com",
    "compute-optimizer.amazonaws.com",
    "cost-optimization-hub.bcm.amazonaws.com",
    "guardduty.amazonaws.com",
    "securityhub.amazonaws.com",
    "sso.amazonaws.com",
  ]

  lifecycle {
    prevent_destroy = true
  }
}

# Closing an account takes 90 days and its email can't be reused, so Terraform never destroys it
resource "aws_organizations_account" "backup" {
  name              = "neon1-backup"
  email             = var.email
  role_name         = "OrganizationAccountAccessRole"
  close_on_deletion = false

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [role_name]
  }
}

# Lets AWS Backup copy between the organization's accounts
resource "aws_backup_global_settings" "this" {
  global_settings = {
    isCrossAccountBackupEnabled     = "true"
    isDelegatedAdministratorEnabled = "false"
    isMpaEnabled                    = "false"
  }
}


# --- Fences around the backup account ---


# A service control policy binds everyone in the member account, its root included. Only the main account can
# lift it. Backups still expire on schedule: AWS Backup's own service role isn't bound
resource "aws_organizations_policy" "backup" {
  name        = "neon1-backup-account"
  description = "No deleting backups, no root, no users or keys, no leaving"
  type        = "SERVICE_CONTROL_POLICY"

  content = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CopiesStay"
        Effect = "Deny"
        Action = [
          "backup:DeleteRecoveryPoint", "backup:UpdateRecoveryPointLifecycle", "backup:DisassociateRecoveryPoint",
          "backup:DeleteBackupVault", "backup:DeleteBackupVaultLockConfiguration", "backup:PutBackupVaultLockConfiguration",
          "backup:DeleteBackupVaultAccessPolicy", "backup:PutBackupVaultAccessPolicy",
        ]
        Resource = "*"
      },
      {
        Sid       = "NoRoot"
        Effect    = "Deny"
        Action    = "*"
        Resource  = "*"
        Condition = { ArnLike = { "aws:PrincipalArn" = "arn:aws:iam::*:root" } }
      },
      {
        Sid      = "NoUsersOrKeys"
        Effect   = "Deny"
        Action   = ["iam:CreateUser", "iam:CreateAccessKey", "iam:CreateLoginProfile", "organizations:LeaveOrganization", "account:CloseAccount"]
        Resource = "*"
      },
    ]
  })

  depends_on = [aws_organizations_organization.this]
}

# Attached after the vault exists, since it also stops changes to the lock and the vault policy
resource "aws_organizations_policy_attachment" "backup" {
  policy_id = aws_organizations_policy.backup.id
  target_id = aws_organizations_account.backup.id

  depends_on = [aws_backup_vault_lock_configuration.copies, aws_backup_vault_policy.copies]
}

# The role AWS made trusts the whole main account. Narrowed to the one full administrator, so the daily operator
# role and CI can't get in
import {
  provider = aws.backup
  to       = aws_iam_role.entry
  id       = "OrganizationAccountAccessRole"
}

resource "aws_iam_role" "entry" {
  provider = aws.backup
  name     = "OrganizationAccountAccessRole"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${var.expected_account_id}:user/${var.admin_user}" }
      Action    = "sts:AssumeRole"
    }]
  })

  lifecycle {
    prevent_destroy = true
  }
}


# --- The copies ---


# Encrypted with the AWS managed backup key, which nobody can delete. DynamoDB and S3 copies are re-encrypted
# with the destination's key, so no key is shared between the accounts
resource "aws_backup_vault" "copies" {
  provider = aws.backup
  name     = "neon1-backup-copies"

  depends_on = [aws_iam_role.entry]
}

# Governance mode. Never add changeable_for_days: that is compliance mode, which nobody can undo
resource "aws_backup_vault_lock_configuration" "copies" {
  provider           = aws.backup
  backup_vault_name  = aws_backup_vault.copies.name
  min_retention_days = 35
}

# The main account may copy in, and nothing else
resource "aws_backup_vault_policy" "copies" {
  provider          = aws.backup
  backup_vault_name = aws_backup_vault.copies.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${var.expected_account_id}:root" }
      Action    = "backup:CopyIntoBackupVault"
      Resource  = "*"
    }]
  })
}

# For restoring a copy, here in the backup account
resource "aws_iam_role" "restore" {
  provider = aws.backup
  name     = "neon1-restore"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "backup.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })

  depends_on = [aws_iam_role.entry]
}

resource "aws_iam_role_policy_attachment" "restore" {
  provider = aws.backup
  for_each = toset([
    "service-role/AWSBackupServiceRolePolicyForRestores",
    "AWSBackupServiceRolePolicyForS3Restore",
  ])
  role       = aws_iam_role.restore.name
  policy_arn = "arn:aws:iam::aws:policy/${each.value}"
}

# AWS's restore policies can write to any bucket. This keeps files in this account, out of the trail's bucket
resource "aws_iam_role_policy" "restore_here" {
  provider = aws.backup
  name     = "restore-only-here"
  role     = aws_iam_role.restore.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect      = "Deny"
        Action      = ["s3:PutObject", "s3:DeleteObject", "s3:DeleteObjectVersion"]
        NotResource = "arn:aws:s3:::neon1-restored-*"
      },
      {
        Effect    = "Deny"
        Action    = "s3:PutObject"
        Resource  = "*"
        Condition = { StringNotEquals = { "aws:ResourceAccount" = aws_organizations_account.backup.id } }
      },
    ]
  })
}

# For sending a copy back to the main account's vault, to be restored there
resource "aws_iam_role_policy" "return" {
  provider = aws.backup
  name     = "return-copies"
  role     = aws_iam_role.restore.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "backup:CopyFromBackupVault", Resource = "*" },
      {
        Effect   = "Allow"
        Action   = "backup:CopyIntoBackupVault"
        Resource = "arn:aws:backup:us-east-1:${var.expected_account_id}:backup-vault:neon1-backup"
      },
    ]
  })
}


# --- Spend ---


# Watched from the main account, which pays the bill
resource "aws_budgets_budget" "backup" {
  name         = "neon1-backup-account"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_filter {
    name   = "LinkedAccount"
    values = [aws_organizations_account.backup.id]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = var.alert_emails
  }
}


output "vault_arn" {
  description = "Where the account stack copies its backups."
  value       = aws_backup_vault.copies.arn
}

output "account_id" {
  description = "The backup account."
  value       = aws_organizations_account.backup.id
}
