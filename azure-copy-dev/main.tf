# azure-copy-dev/main.tf - Dev's copy: made-up data, every six days since a full copy is about 3.5 GB


# Lets AWS roles prove who they are to another cloud. One setting for the whole account, which production reads
resource "aws_iam_outbound_web_identity_federation" "this" {
  # Production's sign-in to Azure depends on it
  lifecycle {
    prevent_destroy = true
  }
}


module "copy" {
  source = "../azure-copy"

  env                 = "dev"
  expected_account_id = var.expected_account_id
  issuer              = aws_iam_outbound_web_identity_federation.this.issuer_identifier
  alert_email         = var.alert_email
  age_recipient       = var.age_recipient
  location            = var.location
  log_groups          = var.log_groups
  locked              = false
  log_days            = 90
  data_schedule       = "rate(6 days)"
  # Shorter than production's: a full window took 790 of the job's 900 seconds here
  log_window_days = 8
  ping_data       = var.ping_data
  ping_logs       = var.ping_logs
  budget_start    = "2026-12-01T00:00:00Z"
}


output "storage_account" {
  value = module.copy.storage_account
}
